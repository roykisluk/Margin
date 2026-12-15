import Foundation

/// A highlight on one page: one rect per line of text, as fractions of the page as shown (like `Question.rect`).
public struct Highlight: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int            // from 0
  public var color: String
  public var rects: [MarkRect]
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public init(id: String = Question.newID(), page: Int, color: String, rects: [MarkRect], createdAt: Date = Date(),
              updatedAt: Date? = nil, deleted: Bool? = nil) {
    self.id = id; self.page = page; self.color = color; self.rects = rects
    self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt; self.deleted = deleted
  }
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
  public var ink: [Int: PageInk]
}

/// `<folder>/Annotations/<pdfID>/h-<id>.json` and `ink-<page>.json`, in the app's own folder and, if picked, the
/// shared one; merged like `ChatStore` (the later `updatedAt` wins; a deleted highlight stays as a tombstone).
public final class AnnotationStore {
  let local: URL
  public let shared: URL?
  private let chats: ChatStore   // for its folder check and coordinated file access
  public init(local: URL, shared: URL?) { self.local = local; self.shared = shared; chats = ChatStore(local: local, shared: shared) }

  public func load(_ pdf: String) -> PaperAnnotations {
    let mine = read(local, pdf), theirs = sharedReady.map { read($0, pdf) } ?? ([:], [:])
    var hs = mine.0, ink = mine.1
    for (id, h) in theirs.0 where hs[id].map({ h.updatedAt > $0.updatedAt }) ?? true { hs[id] = h }
    for (p, i) in theirs.1 where ink[p].map({ i.updatedAt > $0.updatedAt }) ?? true { ink[p] = i }
    for (id, h) in hs {
      if mine.0[id].map({ $0.updatedAt < h.updatedAt }) ?? true { try? write(h, "h-\(id)", pdf, to: local) }
      if let s = sharedReady, theirs.0[id].map({ $0.updatedAt < h.updatedAt }) ?? true { try? write(h, "h-\(id)", pdf, to: s) }
    }
    for (p, i) in ink {
      if mine.1[p].map({ $0.updatedAt < i.updatedAt }) ?? true { try? write(i, "ink-\(p)", pdf, to: local) }
      if let s = sharedReady, theirs.1[p].map({ $0.updatedAt < i.updatedAt }) ?? true { try? write(i, "ink-\(p)", pdf, to: s) }
    }
    return PaperAnnotations(highlights: hs.values.filter { $0.deleted != true }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) },
                            ink: ink)
  }

  public func save(_ h: Highlight, _ pdf: String) throws { try save(h, "h-\(h.id)", pdf) }

  public func delete(_ h: Highlight, _ pdf: String) throws {
    var gone = h
    gone.rects = []; gone.deleted = true; gone.updatedAt = max(Date(), h.updatedAt.addingTimeInterval(0.001))
    try save(gone, pdf)
  }

  public func saveInk(_ ink: PageInk, _ pdf: String) throws { try save(ink, "ink-\(ink.page)", pdf) }

  var sharedReady: URL? { chats.sharedReady }

  private func save<T: Encodable>(_ v: T, _ name: String, _ pdf: String) throws {
    try write(v, name, pdf, to: local)
    if let s = sharedReady { try? write(v, name, pdf, to: s) }   // shared is a copy: a failure there loses nothing
  }

  private func read(_ root: URL, _ pdf: String) -> ([String: Highlight], [Int: PageInk]) {
    let dir = root.appendingPathComponent("Annotations/\(pdf)", isDirectory: true)
    var hs: [String: Highlight] = [:], ink: [Int: PageInk] = [:]
    chats.coordinate(dir, writing: false) { dir in
      let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
      for f in files where f.pathExtension == "json" {
        // a damaged file is skipped and left where it is
        guard let d = try? Data(contentsOf: f) else { continue }
        let n = f.lastPathComponent
        if n.hasPrefix("h-"), let h = try? ChatStore.decoder.decode(Highlight.self, from: d) { hs[h.id] = h }
        else if n.hasPrefix("ink-"), let i = try? ChatStore.decoder.decode(PageInk.self, from: d) { ink[i.page] = i }
      }
    }
    return (hs, ink)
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
