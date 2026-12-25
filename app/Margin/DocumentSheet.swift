import SwiftUI
import MarginCore

/// "Edit a Document": the live decks (a Claude Code session on this Mac edits them), then the documents Claude may edit, from the
/// relay's list, asked for when the sheet opens. `documentGroups` decides what is listed where.
struct DocumentSheet: View {
  let decks: [(id: String, info: LiveInfo)]
  let library: [Recent]
  let close: () -> Void
  let openDeck: (String) -> Void
  let open: (DocumentRow) -> Void
  @State private var all: [String]?
  @State private var problem: String?
  @State private var search = ""
  @State private var showAll = false

  var body: some View {
    let live = decks.filter { found(search, in: documentName($0.info.main)) }
    let groups = documentGroups(all ?? [], library: library, search: search, showAll: showAll)
    NavigationStack {
      List {
        if !live.isEmpty {
          Section("Live Slides") {
            ForEach(live, id: \.id) { d in
              Button { openDeck(d.id) } label: {
                row(documentName(d.info.main), LiveDeck.hears(d.info) ? "Live now" : "Not live: the last build")
              }
            }
          }
        }
        ForEach(groups, id: \.rows[0].path) { g in
          Section(g.title) {
            ForEach(g.rows, id: \.path) { r in
              Button { open(r) } label: { row(r.name, r.path, r.path.lowercased().hasSuffix(".typ") ? "Typst" : "LaTeX") }
            }
          }
        }
        if let problem { Text(problem).foregroundStyle(.secondary) } else if all == nil { ProgressView().frame(maxWidth: .infinity) }
        if all?.isEmpty == false, search.isEmpty {
          Section { Toggle("Show All", isOn: $showAll) } footer: { Text("Also those in archive, examples, themes, sources and hidden folders. A search looks there too.") }
        }
      }
      .overlay { if !search.isEmpty, problem == nil, all != nil, live.isEmpty, groups.isEmpty { ContentUnavailableView.search(text: search) } }
      .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or folder")
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .navigationTitle("Edit a Document")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", action: close).keyboardShortcut(.cancelAction) } }
    }
    .task {
      guard let relay = ReaderController.relay,
            let got = try? await EditRelay(base: relay, session: ReaderController.session).documents() else {
        return problem = "The relay did not answer"
      }
      all = got
      if got.isEmpty { problem = "The relay has no documents to edit" }
    }
  }

  func row(_ name: String, _ under: String, _ tag: String? = nil) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).foregroundStyle(Color.primary)
        Text(under).font(.caption).foregroundStyle(Color.secondary)
      }
      Spacer()
      if let tag {
        Text(tag).font(.caption2).foregroundStyle(Color.secondary).padding(.horizontal, 6).padding(.vertical, 2)
          .background(Color(.tertiarySystemFill), in: .capsule)
      }
    }
  }
}
