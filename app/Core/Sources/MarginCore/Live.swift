import Foundation
import CoreGraphics
import PDFKit

/// Live slides: the files Margin and the Claude Code plugin (`plugin/`) share while a Typst deck is marked on the Mac. One
/// folder per deck, named by `documentID` of the main file's path: `live.json`, `deck.pdf` and `replies/<id>.json` are
/// written by the plugin only, `marks/` by Margin only. Every file is put in place whole, and one that does not read is
/// skipped until the next look.
public enum LiveShape: String, Codable { case arrow, line, draw, circle, box, text }   // text: Ask Claude on a selection

/// The shape a key picks: a l d c b. `key` is the key's place on the keyboard (its USB number, A is 4), which counts when a
/// keyboard that is not Latin is on, as after a Hebrew note.
public func liveShape(typed: String, key: Int) -> LiveShape? {
  let shapes: [Character: LiveShape] = ["a": .arrow, "l": .line, "d": .draw, "c": .circle, "b": .box]
  if let c = typed.lowercased().first, c.isASCII { return shapes[c] }
  return (4...29).contains(key) ? shapes[Character(UnicodeScalar(UInt8(97 + key - 4)))] : nil
}

/// Fractions of the page as shown, from its top left.
public struct LivePoint: Codable, Equatable {
  public var x, y: Double
  public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// What the person wrote at a mark. The id is new for each: the plugin sends every message once.
public struct LiveMessage: Codable, Equatable {
  public var id, text: String
  public var at: Date
  public init(id: String, text: String, at: Date) { self.id = id; self.text = text; self.at = at.toMillisecond }
}

extension Date {
  /// As exact as the files keep it, so a message read back equals the one saved.
  var toMillisecond: Date { Date(timeIntervalSince1970: (timeIntervalSince1970 * 1000).rounded() / 1000) }
}

public struct LiveMark: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int                 // from 0
  public var label: String             // the slide's number
  public var click: Int                // which page of that slide, from 1
  public var shape: LiveShape
  public var strokes: [[LivePoint]]
  public var words: String             // the shape in words
  public var under, pageText: String   // the text under the shape; the page's
  public var messages: [LiveMessage]   // the note, then what was typed in the bubble
  public var cleared: Bool?
  public init(id: String, page: Int, label: String, click: Int, shape: LiveShape, strokes: [[LivePoint]], words: String,
              under: String, pageText: String, messages: [LiveMessage], cleared: Bool? = nil) {
    self.id = id; self.page = page; self.label = label; self.click = click; self.shape = shape; self.strokes = strokes
    self.words = words; self.under = under; self.pageText = pageText; self.messages = messages; self.cleared = cleared
  }
}

/// What Claude said to each message (`to`), and where the mark stands: working, done, answer or failed.
public struct LiveReply: Codable, Equatable {
  public struct Turn: Codable, Equatable {
    public var to, text: String
    public init(to: String, text: String) { self.to = to; self.text = text }
  }
  public var state: String
  public var turns: [Turn]
  public init(state: String, turns: [Turn]) { self.state = state; self.turns = turns }
}

/// Where a mark stands: "waiting" until the plugin has sent its newest message, then what the plugin says of it.
public func liveState(_ m: LiveMark, _ r: LiveReply?) -> String {
  guard let r, let last = m.messages.last else { return "waiting" }
  return r.state == "working" || r.turns.contains { $0.to == last.id } ? r.state : "waiting"
}

public struct LiveInfo: Codable, Equatable {
  public var main, root, session: String
  public var beat: Date                // written every 2 s while the session listens
  public var error: String?            // the last build's, until one works
  public init(main: String, root: String, session: String, beat: Date, error: String? = nil) {
    self.main = main; self.root = root; self.session = session; self.beat = beat; self.error = error
  }
}

public struct LiveFolder {
  public let url: URL
  public init(_ url: URL) { self.url = url }

  /// Every deck that is or was live, the one heard from last first.
  public static func all(in root: URL) -> [(id: String, info: LiveInfo)] {
    ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
      .compactMap { u in LiveFolder(u).info().map { (u.lastPathComponent, $0) } }
      .sorted { $0.info.beat > $1.info.beat }
  }

  public var pdf: URL { url.appendingPathComponent("deck.pdf") }
  public func info() -> LiveInfo? { Self.read(url.appendingPathComponent("live.json")) }

  /// In the order they were made.
  public func marks() -> [LiveMark] {
    let all: [String: LiveMark] = readAll("marks")
    return all.values.sorted { ($0.messages.first?.at ?? .distantPast, $0.id) < ($1.messages.first?.at ?? .distantPast, $1.id) }
  }

  /// By the mark's id.
  public func replies() -> [String: LiveReply] { readAll("replies") }

  /// The pages of the build that the marks are placed on, as Margin last showed it (`shown.json`, Margin's own): a deck can be
  /// built many times while it is closed.
  public func shownPages() -> [(label: String, text: String)]? {
    let p: [[String]]? = Self.read(url.appendingPathComponent("shown.json"))
    return p?.map { ($0.first ?? "", $0.last ?? "") }
  }

  public func saveShown(_ pages: [(label: String, text: String)]) throws {
    try JSONEncoder().encode(pages.map { [$0.label, $0.text] }).write(to: url.appendingPathComponent("shown.json"), options: .atomic)
  }

  /// The pictures first: the plugin sends a mark as soon as it sees it. `nil` leaves the pictures there as they are.
  public func save(_ m: LiveMark, picture: Data?, marked: Data?) throws {
    let dir = url.appendingPathComponent("marks"), fm = FileManager.default
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)   // what is put here reaches Claude
    try picture?.write(to: dir.appendingPathComponent("\(m.id).png"), options: .atomic)
    try marked?.write(to: dir.appendingPathComponent("\(m.id)-marked.png"), options: .atomic)
    let e = JSONEncoder()
    e.dateEncodingStrategy = .custom { d, e in
      var c = e.singleValueContainer()
      try c.encode((d + 0.0002).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))   // it cuts, not rounds
    }
    try e.encode(m).write(to: dir.appendingPathComponent("\(m.id).json"), options: .atomic)
  }

  private func readAll<T: Decodable>(_ name: String) -> [String: T] {
    let files = (try? FileManager.default.contentsOfDirectory(at: url.appendingPathComponent(name), includingPropertiesForKeys: nil)) ?? []
    return Dictionary(files.filter { $0.pathExtension == "json" }.compactMap { u in
      Self.read(u).map { (u.deletingPathExtension().lastPathComponent, $0) }
    }, uniquingKeysWith: { a, _ in a })
  }

  private static func read<T: Decodable>(_ u: URL) -> T? {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { d in   // JavaScript writes milliseconds; a date without them is read too
      let s = try d.singleValueContainer().decode(String.self)
      return try ((try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? Date(s, strategy: .iso8601)).toMillisecond
    }
    return (try? Data(contentsOf: u)).flatMap { try? d.decode(T.self, from: $0) }
  }
}

/// The shape in words, for the prompt. An arrow and a line keep their direction; the rest is given by its corners.
public func liveWords(_ s: LiveShape, _ strokes: [[LivePoint]]) -> String {
  let all = strokes.flatMap { $0 }
  guard var a = all.first, var b = all.last else { return s.rawValue }
  if s != .arrow, s != .line {
    (a, b) = (LivePoint(x: all.map(\.x).min()!, y: all.map(\.y).min()!), LivePoint(x: all.map(\.x).max()!, y: all.map(\.y).max()!))
  }
  func at(_ p: LivePoint) -> String { "\(Int((p.x * 100).rounded()))%, \(Int((p.y * 100).rounded()))%" }
  let name = s == .draw ? "drawing" : s == .text ? "selected text" : s.rawValue
  return "\(name) from \(at(a)) to \(at(b)) (from the left, from the top)"
}

/// `pageMap` for slides, which often have a page put in right beside one that changed: between two pages whose text stayed
/// the same, each old page goes to the new one that shares most of its words, in order; the slide's number and click
/// settle a tie. Without labels it is `pageMap`.
public func livePageMap(_ old: [(label: String, text: String)], _ new: [(label: String, text: String)]) -> [Int] {
  guard !new.isEmpty, (old + new).contains(where: { !$0.label.isEmpty }) else { return pageMap(old.map(\.text), new.map(\.text)) }
  var gone = Set<Int>(), added = Set<Int>()
  for change in new.map(\.text).difference(from: old.map(\.text)) {
    switch change {
    case .remove(let i, _, _): gone.insert(i)
    case .insert(let i, _, _): added.insert(i)
    }
  }
  func words(_ s: String) -> Set<Substring> { Set(s.lowercased()[...].split { !$0.isLetter && !$0.isNumber }) }
  let oldClicks = liveClicks(old.map(\.label)), newClicks = liveClicks(new.map(\.label))
  // each page's words once: a footer with the slide's number makes every page after a new slide a changed one
  let oldWords = Dictionary(uniqueKeysWithValues: gone.map { ($0, words(old[$0].text)) })
  let newWords = Dictionary(uniqueKeysWithValues: added.map { ($0, words(new[$0].text)) })
  /// The words count most, so a slide put in and another taken out do not leave every page in its old place; pages with
  /// nothing in common still pair (as in `pageMap`), and then the label and click settle it.
  func score(_ i: Int, _ j: Int) -> Double {
    let a = oldWords[i]!, b = newWords[j]!
    let shared = a.count < b.count ? a.reduce(0) { $0 + (b.contains($1) ? 1 : 0) } : b.reduce(0) { $0 + (a.contains($1) ? 1 : 0) }
    let all = a.count + b.count - shared, same = old[i].label == new[j].label && oldClicks[i] == newClicks[j]
    return 0.05 + (all == 0 ? 0 : Double(shared) / Double(all)) + (same ? 1e-6 : 0)
  }
  var map: [Int] = [], j = 0   // j: the next new page not passed yet
  while map.count < old.count {
    let i = map.count
    var m = 0, n = 0           // the stretch of changed pages that starts here
    while gone.contains(i + m) { m += 1 }
    while added.contains(j + n) { n += 1 }
    // best[a][b]: the best total for the stretch's old pages from a on and new ones from b on
    var best = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: m + 1)
    var pair = best
    for a in stride(from: m - 1, through: 0, by: -1) {
      for b in stride(from: n - 1, through: 0, by: -1) {
        pair[a][b] = score(i + a, j + b) + best[a + 1][b + 1]
        best[a][b] = max(pair[a][b], best[a + 1][b], best[a][b + 1])
      }
    }
    var b = 0
    for a in 0..<m {
      while b < n, pair[a][b] < best[a][b], best[a][b + 1] == best[a][b] { b += 1 }
      if b < n, pair[a][b] == best[a][b] { map.append(j + b); b += 1 }
      else { map.append(max(0, j + b - 1)) }   // removed: the page before
    }
    j += n
    if map.count < old.count { map.append(j); j += 1 }   // the unchanged page that ends the stretch
  }
  return map
}

/// Which page of its slide each page is, from 1: its place among the pages with the same label.
public func liveClicks(_ labels: [String]) -> [Int] {
  var seen: [String: Int] = [:]
  return labels.map { seen[$0, default: 0] += 1; return seen[$0]! }
}

/// The page as shown, small: enough to see what changed on it.
public func pageImage(_ page: PDFPage, width: Int = 768) -> CGImage? {
  let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
  let w = turned ? box.height : box.width, h = turned ? box.width : box.height
  guard w > 0, h > 0, let c = picture(width, max(1, Int((CGFloat(width) * h / w).rounded()))) else { return nil }
  c.scaleBy(x: CGFloat(c.width) / w, y: CGFloat(c.height) / h)
  page.draw(with: .cropBox, to: c)
  return c.makeImage()
}

/// The parts of a page that differ between two pictures of it, in fractions from the top left. The pictures are compared in a
/// grid `cells` wide, and changed cells that touch, or nearly do, make one part. Pictures of different sizes: nothing.
public func changedRects(_ a: CGImage, _ b: CGImage, cells: Int = 48) -> [MarkRect] {
  guard a.width == b.width, a.height == b.height, a.width > 0 else { return [] }
  let side = 8, rows = max(1, Int((Double(cells * a.height) / Double(a.width)).rounded()))   // 8 by 8 pixels to a cell
  func pixels(_ i: CGImage) -> [UInt8]? {
    guard let c = picture(cells * side, rows * side) else { return nil }
    c.draw(i, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    return c.data.map { Array(UnsafeRawBufferPointer(start: $0, count: c.bytesPerRow * c.height)) }
  }
  guard let p = pixels(a), let q = pixels(b) else { return [] }
  let line = p.count / (rows * side)
  var changed = Set<[Int]>()
  for y in 0..<rows * side {
    for x in 0..<cells * side * 4 where abs(Int(p[y * line + x]) - Int(q[y * line + x])) > 24 { changed.insert([x / 4 / side, y / side]) }
  }
  var out: [MarkRect] = []
  while let first = changed.popFirst() {
    var part = [first], next = 0
    while next < part.count {
      let c = part[next]
      next += 1
      for dx in -2...2 { for dy in -2...2 { if let n = changed.remove([c[0] + dx, c[1] + dy]) { part.append(n) } } }
    }
    let xs = part.map { $0[0] }, ys = part.map { $0[1] }
    out.append(MarkRect(x: Double(xs.min()!) / Double(cells), y: Double(ys.min()!) / Double(rows),
                        w: Double(xs.max()! - xs.min()! + 1) / Double(cells), h: Double(ys.max()! - ys.min()! + 1) / Double(rows)))
  }
  return out
}

/// A white picture to draw in.
private func picture(_ w: Int, _ h: Int) -> CGContext? {
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
  c?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
  c?.fill(CGRect(x: 0, y: 0, width: w, height: h))
  return c
}
