import Foundation

/// A PDF opened before, and where the reader left it. `id` is its `pdfID`, so a Mail copy and the file in Files are
/// one entry. It is found again by `bookmark` (opened in place) or by `ownFile`, a path relative to the app's
/// documents (a copy handed over, as from Mail). `y` is how far down the page the view starts, in the page's points as
/// shown; `scale` 0 means fit to width. `name`, `folder` and `pinned` are the library's own: the file is never renamed
/// or moved. `repository` is the relay's name for the repository Claude may read for this paper's questions. `document` is
/// the relay's name for the document this is the built PDF of, which Claude edits as the pen asks (`Edits.swift`); its `id`
/// is a `documentID`. `live` is the folder of a deck a Claude Code session on this Mac rebuilds (`Live.swift`), and stays on it. `pinned`, `repository`, `document` and `changedAt` are optional only so that data saved before them still reads. `changedAt` is
/// when the name, folder, pin or place last changed: between two devices the later one wins.
public struct Recent: Codable, Equatable {
  public var id: String
  public var name: String
  public var folder: String?
  public var pinned: Bool?
  public var repository: String?
  public var document: String?
  public var live: String?
  public var bookmark: Data?
  public var ownFile: String?
  public var page: Int
  public var y: Double
  public var scale: Double
  public var openedAt: Date
  public var changedAt: Date?
  public init(id: String, name: String, bookmark: Data?, ownFile: String?, page: Int = 0, y: Double = 0,
              scale: Double = 0, openedAt: Date = Date()) {
    self.id = id; self.name = name; self.bookmark = bookmark; self.ownFile = ownFile
    self.page = page; self.y = y; self.scale = scale; self.openedAt = openedAt
  }
}

/// The library: every PDF opened, newest first, kept in `UserDefaults`. A folder is a label on its papers, so it exists
/// while it holds one. With `mirror` set (the shared chats folder), `sync()` merges it with the folder's
/// `library.json`, which every device reads and writes. A removed paper leaves its id and the time in `removed`, so a
/// sync with a device that still has it removes it there instead of bringing it back.
public final class Recents {
  public static let key = "recents", removedKey = "recentsRemoved"
  let defaults: UserDefaults
  public private(set) var list: [Recent]
  public private(set) var removed: [String: Date]
  public var mirror: URL?
  var inCloud: (URL) -> Bool = ChatStore.isInCloud   // the tests say which

  public init(_ defaults: UserDefaults = .standard) {
    self.defaults = defaults
    list = (try? JSONDecoder().decode([Recent].self, from: defaults.data(forKey: Self.key) ?? Data())) ?? []
    removed = (try? JSONDecoder().decode([String: Date].self, from: defaults.data(forKey: Self.removedKey) ?? Data())) ?? [:]
  }

  /// Puts `r` first. If it was there before, its place (page, y, scale), name, folder, pin and repository are kept. Returns the
  /// entry as saved.
  @discardableResult public func opened(_ r: Recent) -> Recent {
    var r = r
    if let old = list.first(where: { $0.id == r.id }) {
      r.page = old.page; r.y = old.y; r.scale = old.scale; r.name = old.name; r.folder = old.folder; r.pinned = old.pinned
      r.repository = old.repository; r.document = r.document ?? old.document; r.live = r.live ?? old.live
      r.changedAt = old.changedAt
    } else { r.changedAt = Date() }   // later than a removal on another device, so opening it again brings it back
    list = [r] + list.filter { $0.id != r.id }
    save()
    return r
  }

  public func update(_ id: String, _ change: (inout Recent) -> Void) {
    guard let i = list.firstIndex(where: { $0.id == id }) else { return }
    change(&list[i])
    list[i].changedAt = Date()
    save()
  }

  /// Empties the library without noting removals, so a sync brings every paper back (the UI tests' fresh start).
  public func forget() {
    list = []; removed = [:]
    save()
  }

  public func remove(_ id: String) {
    list.removeAll { $0.id == id }
    removed[id] = Date()
    save()
  }

  /// The folders in use, by name.
  public var folders: [String] { Set(list.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

  func save() {
    defaults.set(try? JSONEncoder().encode(list), forKey: Self.key)
    defaults.set(try? JSONEncoder().encode(removed), forKey: Self.removedKey)
  }

  struct Library: Codable { var papers: [Recent]; var removed: [String: Date] }

  /// Reads `library.json` in `mirror`, merges, and writes the result here and there. The file leaves out `bookmark`
  /// and `ownFile`: they find the PDF on this device only, and live decks, which are there only. A mirror folder that is not there is not made.
  /// A file still in iCloud is neither waited for (this runs on the main thread) nor written over: it is fetched, and `later` runs once it is here.
  public func sync(later: (() -> Void)? = nil) {
    guard let m = mirror else { return }
    var dir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: m.path, isDirectory: &dir), dir.boolValue else { return }
    let file = m.appendingPathComponent("library.json")
    if inCloud(file) {
      DispatchQueue.global(qos: .userInitiated).async {
        _ = try? Data(contentsOf: file)
        DispatchQueue.main.async { if !self.inCloud(file) { later?() } }
      }
      return
    }
    var theirs = Library(papers: [], removed: [:]), err: NSError?
    NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &err) { u in
      if let d = try? Data(contentsOf: u), let l = try? JSONDecoder().decode(Library.self, from: d) { theirs = l }
    }
    (list, removed) = Self.merge(list, removed, theirs.papers, theirs.removed)
    save()
    let out = Library(papers: list.filter { $0.live == nil }.map { var r = $0; r.bookmark = nil; r.ownFile = nil; return r }, removed: removed)
    guard let data = try? JSONEncoder().encode(out) else { return }
    NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &err) { u in
      try? data.write(to: u, options: .atomic)
    }
  }

  /// Paper by paper, the later `changedAt` wins (this device's on a tie), keeping this device's `bookmark` and
  /// `ownFile` and the later `openedAt`. A paper removed at or after its last change is left out. Newest opened first.
  static func merge(_ mine: [Recent], _ myRemoved: [String: Date], _ theirs: [Recent], _ theirRemoved: [String: Date])
    -> ([Recent], [String: Date]) {
    let removed = myRemoved.merging(theirRemoved, uniquingKeysWith: max)
    var byID = [String: Recent]()
    for var t in theirs { t.bookmark = nil; t.ownFile = nil; byID[t.id] = t }
    for m in mine {
      guard var t = byID[m.id] else { byID[m.id] = m; continue }
      let keep = (t.changedAt ?? .distantPast) > (m.changedAt ?? .distantPast) ? t : m
      t = keep
      t.bookmark = m.bookmark; t.ownFile = m.ownFile; t.openedAt = max(m.openedAt, byID[m.id]!.openedAt)
      byID[m.id] = t
    }
    let list = byID.values.filter { r in removed[r.id].map { $0 < (r.changedAt ?? .distantPast) } ?? true }
    return (list.sorted { ($0.openedAt, $0.id) > ($1.openedAt, $1.id) }, removed)
  }
}
