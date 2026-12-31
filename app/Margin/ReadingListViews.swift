import SwiftUI
import MarginCore

extension ReaderController {
  /// Made anew each time: picking a chats folder changes where the lists are shared.
  var lists: ReadingLists { ReadingLists(local: Self.chatsFolder, shared: store.shared) }
}

/// A reading list screen in the app's navigation. The reader's tap may have hidden the bar.
final class ReadingListController<V: View>: UIHostingController<V> {
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    navigationController?.setNavigationBarHidden(false, animated: animated)
  }
}

private let back = NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)

private func progress(_ l: ReadingList) -> String {
  l.items.isEmpty ? "Empty" : "\(l.items.filter(\.read).count) of \(l.items.count) read"
}

/// Every list, by name.
struct ReadingListsView: View {
  let store: () -> ReadingLists
  let open: (ReadingList) -> Void
  @State private var lists: [ReadingList] = []
  @State private var new: ReadingList?
  @State private var deleting: ReadingList?

  var body: some View {
    List {
      ForEach(lists) { l in
        Button { open(l) } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(l.name)
            Text(progress(l) + (l.purpose.isEmpty ? "" : " · " + l.purpose)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
          }
        }
        .tint(.primary)
      }
      .onDelete { deleting = $0.first.map { lists[$0] } }
    }
    .overlay {
      if lists.isEmpty {
        ContentUnavailableView("No Reading Lists", systemImage: "list.number", description: Text("Tap + to write down what to read, in which order."))
      }
    }
    .navigationTitle("Reading Lists")
    .toolbar { Button("New List", systemImage: "plus") { new = ReadingList(name: "") } }
    .onAppear(perform: load)
    .onReceive(back) { _ in load() }
    .sheet(item: $new) { l in
      ReadingListForm(title: "New List", list: l) { try store().save($0); load() }
    }
    .alert("Delete \(deleting?.name ?? "")?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { l in
      Button("Delete", role: .destructive) { try? store().delete(l.id); load() }
      Button("Cancel", role: .cancel) {}
    } message: { _ in Text("The list and its notes go, on every device. The papers stay in the library.") }
  }

  private func load() { lists = store().load() }
}

/// One list, in its order. A tap on an item opens its paper, or its form if there is no PDF.
struct ReadingListView: View {
  let id: String
  let store: () -> ReadingLists
  let library: () -> [Recent]
  let open: (ReadingItem) -> Void
  @State private var list: ReadingList?
  @State private var papers: [Recent] = []
  @State private var editing: ReadingItem?
  @State private var editingList: ReadingList?

  var body: some View {
    List {
      if let list {
        if !list.purpose.isEmpty { Section("What for") { Text(list.purpose) } }
        if !list.items.isEmpty {
          Section(progress(list)) {
            ForEach(Array(list.items.enumerated()), id: \.element.id) { n, item in row(n + 1, item) }
              .onMove { from, to in arrange { $0.move(fromOffsets: from, toOffset: to) } }
              .onDelete { at in arrange { $0.remove(atOffsets: at) } }
          }
        }
      }
    }
    .overlay {
      if list == nil { ContentUnavailableView("This list was deleted", systemImage: "list.number") }
      else if list?.items.isEmpty == true, list?.purpose.isEmpty == true {
        ContentUnavailableView("Nothing to read yet", systemImage: "list.number",
                               description: Text("Tap +, or hold a paper in the library and choose Add to Reading List."))
      }
    }
    .navigationTitle(list?.name ?? "")
    .toolbar {
      Button("Edit List", systemImage: "pencil") { editingList = list }.disabled(list == nil)
      Button("Add Item", systemImage: "plus") { editing = ReadingItem(title: "") }.disabled(list == nil)
    }
    .onAppear(perform: load)
    .onReceive(back) { _ in load() }
    .sheet(item: $editing) { i in
      ReadingItemForm(item: i, papers: papers) { new in
        try store().update(id) { l in
          if let n = l.items.firstIndex(where: { $0.id == new.id }) { l.items[n] = new } else { l.items.append(new) }
        }
        load()
      }
    }
    .sheet(item: $editingList) { l in
      ReadingListForm(title: "Edit List", list: l) { new in
        try store().update(id) { $0.name = new.name; $0.purpose = new.purpose }
        load()
      }
    }
  }

  private func row(_ n: Int, _ item: ReadingItem) -> some View {
    let paper = papers.first { $0.id == item.paper }, title = paper?.name ?? item.title
    let under = [item.pages.isEmpty ? nil : "Pages \(item.pages)", paper == nil ? "No PDF in the library" : nil].compactMap { $0 }
    return HStack(spacing: 12) {
      Button { change(item) { $0.read.toggle() } } label: {
        Image(systemName: item.read ? "checkmark.circle.fill" : "circle").font(.title3)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(item.read ? "Read: \(title)" : "Not read: \(title)")
      Button { if paper == nil { editing = item } else { open(item) } } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("\(n). \(title)").foregroundStyle(item.read ? .secondary : .primary)
          if !under.isEmpty { Text(under.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary) }
          if !item.note.isEmpty { Text(item.note).font(.subheadline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      Button { editing = item } label: { Image(systemName: "info.circle") }
        .buttonStyle(.borderless)
        .accessibilityLabel("Edit \(title)")
    }
  }

  private func load() { list = store().load().first { $0.id == id }; papers = library() }

  private func change(_ item: ReadingItem, _ edit: (inout ReadingItem) -> Void) {
    try? store().update(id) { l in l.items.firstIndex { $0.id == item.id }.map { edit(&l.items[$0]) } }
    load()   // what was not saved is not shown either
  }

  /// A move or a removal by place: only if the places are still those on the screen, not changed by the other device.
  private func arrange(_ edit: (inout [ReadingItem]) -> Void) {
    let shown = list?.items.map(\.id)
    try? store().update(id) { if $0.items.map(\.id) == shown { edit(&$0.items) } }
    load()
  }
}

/// Cancel and Save around a form. What could not be saved stays on the screen, with the reason; so does what a swipe down would throw away.
private struct Saving<Content: View>: View {
  let title: String
  let ready: Bool, changed: Bool
  let save: () throws -> Void
  @ViewBuilder let content: Content
  @Environment(\.dismiss) private var dismiss
  @State private var problem: String?

  var body: some View {
    NavigationStack {
      Form {
        content
        if let problem { Text("Not saved: \(problem)").foregroundStyle(.red) }
      }
      .autocorrectionDisabled(!ReaderController.typingHelp)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { do { try save(); dismiss() } catch { problem = error.localizedDescription } }.disabled(!ready)
        }
      }
    }
    .interactiveDismissDisabled(changed)
  }
}

private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

struct ReadingListForm: View {
  let title: String
  let save: (ReadingList) throws -> Void
  private let old: ReadingList
  @State private var list: ReadingList
  init(title: String, list: ReadingList, save: @escaping (ReadingList) throws -> Void) {
    self.title = title; self.save = save; old = list
    _list = State(initialValue: list)
  }

  var body: some View {
    Saving(title: title, ready: !trimmed(list.name).isEmpty, changed: list != old) {
      list.name = trimmed(list.name)
      list.purpose = trimmed(list.purpose)
      try save(list)
    } content: {
      Section("Name") { TextField("Networks: theory", text: $list.name) }
      Section("What for") { TextField("Rewriting section 3", text: $list.purpose, axis: .vertical) }
    }
  }
}

struct ReadingItemForm: View {
  let papers: [Recent]
  let save: (ReadingItem) throws -> Void
  private let old: ReadingItem
  @State private var item: ReadingItem
  init(item: ReadingItem, papers: [Recent], save: @escaping (ReadingItem) throws -> Void) {
    self.papers = papers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    self.save = save; old = item
    _item = State(initialValue: item)
  }

  var body: some View {
    let paper = papers.first { $0.id == item.paper }
    Saving(title: "To Read", ready: paper != nil || !trimmed(item.title).isEmpty, changed: item != old) {
      item.title = paper?.name ?? trimmed(item.title)
      item.pages = trimmed(item.pages)
      item.note = trimmed(item.note)
      try save(item)
    } content: {
      Section {
        // ponytail: a plain list of names, no search; a paper's own menu in the library is the quick way
        Picker("PDF", selection: $item.paper) {
          Text("None").tag(String?.none)
          if let id = item.paper, paper == nil { Text("Not in the library").tag(String?.some(id)) }
          ForEach(papers, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
        }
        .pickerStyle(.navigationLink)
        if paper == nil { TextField("Title", text: $item.title) }
      }
      Section {
        TextField("14-22", text: $item.pages)
      } header: { Text("Pages") } footer: { Text("In the PDF's own count, as the library shows it. The paper opens at the first one.") }
      Section("Note") { TextField("Why, and what to look for", text: $item.note, axis: .vertical) }
    }
  }
}
