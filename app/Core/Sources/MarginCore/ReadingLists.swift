import Foundation

/// One thing to read. `paper` is a `Recent.id`, nil while there is no PDF; `title` is what is shown when the library does not have the paper.
/// `pages` is free text ("14-22, 30"), in the PDF's own count.
public struct ReadingItem: Codable, Equatable, Identifiable {
  public var id: String
  public var paper: String?
  public var title: String
  public var pages: String
  public var note: String
  public var read: Bool
  public init(paper: String? = nil, title: String, pages: String = "", note: String = "") {
    id = UUID().uuidString
    self.paper = paper; self.title = title; self.pages = pages; self.note = note
    read = false
  }
}

/// What to read, in the order of `items`, and what for.
public struct ReadingList: Codable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var purpose: String
  public var items: [ReadingItem]
  public var updatedAt: Date
  public var deleted: Bool?
  public init(name: String, purpose: String = "", updatedAt: Date = Date()) {
    id = UUID().uuidString
    self.name = name; self.purpose = purpose; self.updatedAt = updatedAt
    items = []
  }
}

/// The first page written in `pages`, from 0; nil if there is no page number in it.
public func firstPage(_ pages: String) -> Int? {
  guard let digits = pages.split(whereSeparator: { !("0"..."9").contains($0) }).first, let n = Int(digits), n > 0 else { return nil }
  return n - 1
}

/// One file per list, `<folder>/ReadingLists/<id>.json`, here and in the shared folder, merged as the chats are (`ChatStore`): the later
/// change of a list wins as a whole, and a deleted one stays as a file with `deleted: true`.
public final class ReadingLists {
  let local: URL
  let chats: ChatStore
  public init(local: URL, shared: URL?) { self.local = local; chats = ChatStore(local: local, shared: shared) }

  /// By name.
  public func load() -> [ReadingList] {
    merged().values.filter { $0.deleted != true }.sorted {
      let o = $0.name.localizedStandardCompare($1.name)
      return o == .orderedSame ? $0.id < $1.id : o == .orderedAscending
    }
  }

  public func save(_ l: ReadingList) throws {
    try write(l, to: local)
    if let s = chats.sharedReady { try? write(l, to: s) }   // shared is a copy: a failure there loses nothing
  }

  /// Changes the list as it is now, with what the other device did to it. Throws if it was deleted there: what was written is not lost unseen.
  public func update(_ id: String, _ change: (inout ReadingList) -> Void) throws {
    guard var l = merged()[id], l.deleted != true else { throw CocoaError(.fileNoSuchFile) }
    change(&l)
    l.updatedAt = max(Date(), l.updatedAt.addingTimeInterval(0.001))
    try save(l)
  }

  public func delete(_ id: String) throws { try update(id) { $0.items = []; $0.deleted = true } }

  private func merged() -> [String: ReadingList] {
    let mine = read(local), theirs = chats.sharedReady.map(read) ?? [:]
    let all = mine.merging(theirs) { m, t in t.updatedAt > m.updatedAt ? t : m }
    for (id, l) in all {
      if mine[id].map({ $0.updatedAt < l.updatedAt }) ?? true { try? write(l, to: local) }
      if let s = chats.sharedReady, theirs[id].map({ $0.updatedAt < l.updatedAt }) ?? true { try? write(l, to: s) }
    }
    return all
  }

  private func folder(_ root: URL) -> URL { root.appendingPathComponent("ReadingLists", isDirectory: true) }

  private func read(_ root: URL) -> [String: ReadingList] {
    var out: [String: ReadingList] = [:]
    chats.coordinate(folder(root), writing: false) { dir in
      let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
      for f in files where f.pathExtension == "json" {
        // a damaged file is skipped and left where it is
        guard let d = try? Data(contentsOf: f), let l = try? JSONDecoder().decode(ReadingList.self, from: d) else { continue }
        out[l.id] = l
      }
    }
    return out
  }

  private func write(_ l: ReadingList, to root: URL) throws {
    let data = try JSONEncoder().encode(l)   // dates to the full second fraction: `ChatStore`'s whole seconds made two quick changes a tie
    var failure: Error?
    chats.coordinate(folder(root).appendingPathComponent(l.id + ".json"), writing: true) { url in
      do {
        try FileManager.default.createDirectory(at: folder(root), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
      } catch { failure = error }
    }
    if let failure { throw failure }
  }
}
