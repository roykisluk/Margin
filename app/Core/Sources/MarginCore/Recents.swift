import Foundation

/// A PDF opened before, and where the reader left it. `id` is its `pdfID`, so a Mail copy and the file in Files are
/// one entry. It is found again by `bookmark` (opened in place) or by `ownFile`, a path relative to the app's
/// documents (a copy handed over, as from Mail). `y` is how far down the page the view starts, in the page's points as
/// shown; `scale` 0 means fit to width. `name`, `folder` and `pinned` are the library's own: the file is never renamed
/// or moved. `pinned` is optional only so that data saved before it existed still reads.
public struct Recent: Codable, Equatable {
  public var id: String
  public var name: String
  public var folder: String?
  public var pinned: Bool?
  public var bookmark: Data?
  public var ownFile: String?
  public var page: Int
  public var y: Double
  public var scale: Double
  public var openedAt: Date
  public init(id: String, name: String, bookmark: Data?, ownFile: String?, page: Int = 0, y: Double = 0,
              scale: Double = 0, openedAt: Date = Date()) {
    self.id = id; self.name = name; self.bookmark = bookmark; self.ownFile = ownFile
    self.page = page; self.y = y; self.scale = scale; self.openedAt = openedAt
  }
}

/// The library: every PDF opened, newest first, kept in `UserDefaults`. A folder is a label on its papers, so it exists
/// while it holds one.
public final class Recents {
  public static let key = "recents"
  let defaults: UserDefaults
  public private(set) var list: [Recent]

  public init(_ defaults: UserDefaults = .standard) {
    self.defaults = defaults
    list = (try? JSONDecoder().decode([Recent].self, from: defaults.data(forKey: Self.key) ?? Data())) ?? []
  }

  /// Puts `r` first. If it was there before, its place (page, y, scale), name, folder and pin are kept. Returns the entry as
  /// saved.
  @discardableResult public func opened(_ r: Recent) -> Recent {
    var r = r
    if let old = list.first(where: { $0.id == r.id }) {
      r.page = old.page; r.y = old.y; r.scale = old.scale; r.name = old.name; r.folder = old.folder; r.pinned = old.pinned
    }
    list = [r] + list.filter { $0.id != r.id }
    save()
    return r
  }

  public func update(_ id: String, _ change: (inout Recent) -> Void) {
    guard let i = list.firstIndex(where: { $0.id == id }) else { return }
    change(&list[i])
    save()
  }

  public func remove(_ id: String) {
    list.removeAll { $0.id == id }
    save()
  }

  /// The folders in use, by name.
  public var folders: [String] { Set(list.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

  func save() { defaults.set(try? JSONEncoder().encode(list), forKey: Self.key) }
}
