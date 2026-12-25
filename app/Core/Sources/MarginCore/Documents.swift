import Foundation

/// A document on the sheet "Edit a Document": its path as the relay names it, and the library's name for it if it is there.
public struct DocumentRow: Equatable {
  public let path: String, name: String
}

public struct DocumentGroup: Equatable {
  public let title: String, rows: [DocumentRow]
}

/// The relay's documents as that sheet lists them: "Recent" (in the library, last opened first, five at most), then the rest by
/// the folder each sits in. A path with a part named archive, examples, themes or sources, or one that starts with a dot, is
/// left out unless `showAll`; one in "Recent" never is, since it was opened by hand. A search looks through everything.
public func documentGroups(_ all: [String], library: [Recent], search: String = "", showAll: Bool = false) -> [DocumentGroup] {
  let opened = library.filter { $0.document.map(all.contains) ?? false }.sorted { $0.openedAt > $1.openedAt }
  let recent = opened.prefix(5).compactMap(\.document)
  func rows(_ paths: [String]) -> [DocumentRow] {
    paths.map { p in DocumentRow(path: p, name: opened.first { $0.document == p }?.name ?? documentName(p)) }
      .filter { found(search, in: $0.name + "\n" + $0.path) }
  }
  let searching = !search.allSatisfy(\.isWhitespace)
  let rest = rows(all.filter { !recent.contains($0) && (searching || showAll || !isAside($0)) })
  let folders = Dictionary(grouping: rest) { $0.path.split(separator: "/").dropLast().joined(separator: " › ") }
    .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    .map { folder, rows in
      DocumentGroup(title: folder.isEmpty ? "No Folder" : folder,
                    rows: rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }
  return ([DocumentGroup(title: "Recent", rows: rows(recent))] + folders).filter { !$0.rows.isEmpty }
}

/// Every word of the search is somewhere in the text, whatever its case and accents.
public func found(_ search: String, in text: String) -> Bool {
  search.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
}

func isAside(_ path: String) -> Bool {
  path.split(separator: "/").contains { $0.hasPrefix(".") || ["archive", "examples", "themes", "sources"].contains($0.lowercased()) }
}
