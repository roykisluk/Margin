import Foundation

/// A highlight on one page: one rect per line of text, as fractions of the page as shown (like `Question.rect`).
/// With `strike` it is a line through the text instead.
public struct Highlight: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int            // from 0
  public var color: String
  public var rects: [MarkRect]
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public var strike: Bool?        // only in `s-` files, which an older version skips: it would drop the field from an `h-` one
  public init(id: String = Question.newID(), page: Int, color: String, rects: [MarkRect], createdAt: Date = Date(),
              updatedAt: Date? = nil, deleted: Bool? = nil, strike: Bool? = nil) {
    self.id = id; self.page = page; self.color = color; self.rects = rects
    self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt; self.deleted = deleted; self.strike = strike
  }
}

extension MarkRect {
  /// The line through a line of text: a little below the middle, where the small letters are.
  /// ponytail: always level; text that runs up the page would need an upright one.
  public var struck: MarkRect { MarkRect(x: x, y: y + h * 0.56, w: w, h: h * 0.08) }
}

/// Text typed on a page. `x` and `y` are fractions of the page as shown: the top of the text and the side it is read from, the
/// left one, or the right one for Hebrew. They can lie in the room beside the page.
public struct TextBox: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int            // from 0
  public var x, y: Double
  public var text: String
  public var color: String
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public init(id: String = Question.newID(), page: Int, x: Double, y: Double, text: String, color: String, createdAt: Date = Date(),
              updatedAt: Date? = nil, deleted: Bool? = nil) {
    self.id = id; self.page = page; self.x = x; self.y = y; self.text = text; self.color = color
    self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt; self.deleted = deleted
  }
}

/// A page the person wants to find again.
public struct Bookmark: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int            // from 0
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public init(id: String = Question.newID(), page: Int, createdAt: Date = Date(), updatedAt: Date? = nil, deleted: Bool? = nil) {
    self.id = id; self.page = page; self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt; self.deleted = deleted
  }
}

/// Whether a text runs from right to left: its first letter decides.
public func isRightToLeft(_ text: String) -> Bool {
  for u in text.unicodeScalars where u.properties.isAlphabetic {
    return (0x590...0x8FF).contains(u.value) || (0xFB1D...0xFDFF).contains(u.value) || (0xFE70...0xFEFC).contains(u.value)
  }
  return false
}

/// One page's handwriting: a PencilKit drawing's bytes, in page points as shown. Empty `data` means no ink (an erased
/// page is saved empty, so the other device clears it too).
public struct PageInk: Codable, Equatable {
  public var page: Int
  public var data: Data
  public var updatedAt: Date
  public init(page: Int, data: Data, updatedAt: Date = Date()) { self.page = page; self.data = data; self.updatedAt = updatedAt }
}

public struct PaperAnnotations: Equatable {
  public var highlights: [Highlight]
  public var texts: [TextBox]
  public var bookmarks: [Bookmark]
  public var edits: [EditTalk]
  public var ink: [Int: PageInk]
}

/// One file each, and a deleted one stays as a tombstone.
protocol Kept: Codable, Identifiable where ID == String {
  var prefix: String { get }
  var createdAt: Date { get }
  var updatedAt: Date { get set }
  var deleted: Bool? { get set }
}
extension Highlight: Kept { var prefix: String { strike == true ? "s-" : "h-" } }
extension TextBox: Kept { var prefix: String { "t-" } }
extension Bookmark: Kept { var prefix: String { "b-" } }
extension EditTalk: Kept { var prefix: String { "e-" } }

/// `<folder>/Annotations/<pdfID>/h-<id>.json`, `s-<id>.json` (struck out), `t-<id>.json`, `b-<id>.json` (bookmark), `e-<id>.json` and `ink-<page>.json` (an older version skips the kinds
/// it does not know and leaves them alone), in the app's own folder and, if picked, the
/// shared one; merged like `ChatStore` (the later `updatedAt` wins; a deleted highlight stays as a tombstone).
public final class AnnotationStore {
  let local: URL
  public let shared: URL?
  private let chats: ChatStore   // for its folder check and coordinated file access
  public init(local: URL, shared: URL?) { self.local = local; self.shared = shared; chats = ChatStore(local: local, shared: shared) }

  public func load(_ pdf: String) -> PaperAnnotations {
    let mine = read(local, pdf), theirs = sharedReady.map { read($0, pdf) } ?? (highlights: [:], texts: [:], bookmarks: [:], edits: [:], ink: [:])
    var ink = mine.ink
    for (p, i) in theirs.ink where ink[p].map({ i.updatedAt > $0.updatedAt }) ?? true { ink[p] = i }
    for (p, i) in ink {
      if mine.ink[p].map({ $0.updatedAt < i.updatedAt }) ?? true { try? write(i, "ink-\(p)", pdf, to: local) }
      if let s = sharedReady, theirs.ink[p].map({ $0.updatedAt < i.updatedAt }) ?? true { try? write(i, "ink-\(p)", pdf, to: s) }
    }
    return PaperAnnotations(highlights: merge(mine.highlights, theirs.highlights, pdf), texts: merge(mine.texts, theirs.texts, pdf),
                            bookmarks: merge(mine.bookmarks, theirs.bookmarks, pdf), edits: merge(mine.edits, theirs.edits, pdf), ink: ink)
  }

  /// The later of the two copies of each, written wherever it was missing or older; without the deleted ones, oldest first.
  private func merge<T: Kept>(_ mine: [String: T], _ theirs: [String: T], _ pdf: String) -> [T] {
    var all = mine
    for (id, t) in theirs where all[id].map({ t.updatedAt > $0.updatedAt }) ?? true { all[id] = t }
    for (id, t) in all {
      if mine[id].map({ $0.updatedAt < t.updatedAt }) ?? true { try? write(t, t.prefix + id, pdf, to: local) }
      if let s = sharedReady, theirs[id].map({ $0.updatedAt < t.updatedAt }) ?? true { try? write(t, t.prefix + id, pdf, to: s) }
    }
    return all.values.filter { $0.deleted != true }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
  }

  public func save(_ h: Highlight, _ pdf: String) throws { try save(h, h.prefix + h.id, pdf) }
  public func save(_ t: TextBox, _ pdf: String) throws { try save(t, t.prefix + t.id, pdf) }
  public func save(_ b: Bookmark, _ pdf: String) throws { try save(b, b.prefix + b.id, pdf) }
  public func save(_ e: EditTalk, _ pdf: String) throws { try save(e, e.prefix + e.id, pdf) }

  public func delete(_ h: Highlight, _ pdf: String) throws {
    var gone = tombstone(h)
    gone.rects = []
    try save(gone, pdf)
  }

  public func delete(_ t: TextBox, _ pdf: String) throws {
    var gone = tombstone(t)
    gone.text = ""
    try save(gone, pdf)
  }

  public func delete(_ b: Bookmark, _ pdf: String) throws { try save(tombstone(b), pdf) }

  public func delete(_ e: EditTalk, _ pdf: String) throws {
    var gone = tombstone(e)
    gone.turns = []; gone.ink = Data(); gone.texts = []
    try save(gone, pdf)
  }

  private func tombstone<T: Kept>(_ t: T) -> T {
    var gone = t
    gone.deleted = true; gone.updatedAt = max(Date(), t.updatedAt.addingTimeInterval(0.001))
    return gone
  }

  public func saveInk(_ ink: PageInk, _ pdf: String) throws { try save(ink, "ink-\(ink.page)", pdf) }

  var sharedReady: URL? { chats.sharedReady }

  private func save<T: Encodable>(_ v: T, _ name: String, _ pdf: String) throws {
    try write(v, name, pdf, to: local)
    if let s = sharedReady { try? write(v, name, pdf, to: s) }   // shared is a copy: a failure there loses nothing
  }

  private func read(_ root: URL, _ pdf: String) -> (highlights: [String: Highlight], texts: [String: TextBox], bookmarks: [String: Bookmark], edits: [String: EditTalk],
                                                                 ink: [Int: PageInk]) {
    let dir = root.appendingPathComponent("Annotations/\(pdf)", isDirectory: true)
    var hs: [String: Highlight] = [:], ts: [String: TextBox] = [:], bs: [String: Bookmark] = [:], es: [String: EditTalk] = [:], ink: [Int: PageInk] = [:]
    chats.coordinate(dir, writing: false) { dir in
      let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
      for f in files where f.pathExtension == "json" {
        // a damaged file is skipped and left where it is
        guard let d = try? Data(contentsOf: f) else { continue }
        let n = f.lastPathComponent
        if n.hasPrefix("h-") || n.hasPrefix("s-"), let h = try? ChatStore.decoder.decode(Highlight.self, from: d) { hs[h.id] = h }
        else if n.hasPrefix("t-"), let t = try? ChatStore.decoder.decode(TextBox.self, from: d) { ts[t.id] = t }
        else if n.hasPrefix("b-"), let b = try? ChatStore.decoder.decode(Bookmark.self, from: d) { bs[b.id] = b }
        else if n.hasPrefix("e-"), let e = try? ChatStore.decoder.decode(EditTalk.self, from: d) { es[e.id] = e }
        else if n.hasPrefix("ink-"), let i = try? ChatStore.decoder.decode(PageInk.self, from: d) { ink[i.page] = i }
      }
    }
    return (hs, ts, bs, es, ink)
  }

  private func write<T: Encodable>(_ v: T, _ name: String, _ pdf: String, to root: URL) throws {
    let dir = root.appendingPathComponent("Annotations/\(pdf)", isDirectory: true)
    let data = try ChatStore.encoder.encode(v)
    var failure: Error?
    chats.coordinate(dir.appendingPathComponent(name + ".json"), writing: true) { url in
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
      } catch { failure = error }
    }
    if let failure { throw failure }
  }
}
