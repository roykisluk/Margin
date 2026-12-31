import UIKit
import SwiftUI
import MarginCore

/// The first screen: every PDF opened, pinned ones first, then last opened first (or by name), in folders. A name and a folder are the
/// library's own labels: the file itself is never renamed or moved. The same controller with `folder` set shows one
/// folder; the top level shows the way to the reading lists, then the folders first.
final class LibraryController: UICollectionViewController, UIDocumentPickerDelegate, UICollectionViewDragDelegate,
                               UICollectionViewDropDelegate {
  enum Item: Hashable { case reading, folder(String), paper(String) }

  let reader: ReaderController
  let folder: String?
  var recents: Recents { reader.recents }
  var source: UICollectionViewDiffableDataSource<Int, Item>!
  static let sortKey = "libraryByName"
  var byName: Bool {
    get { UserDefaults.standard.bool(forKey: Self.sortKey) }
    set { UserDefaults.standard.set(newValue, forKey: Self.sortKey); reload() }
  }

  init(reader: ReaderController, folder: String? = nil) {
    self.reader = reader
    self.folder = folder
    var list = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
    super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: list))
    list.trailingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipeLeft(ip) }
    list.leadingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipeRight(ip) }
    collectionView.collectionViewLayout = UICollectionViewCompositionalLayout.list(using: list)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = folder ?? "Library"
    let date = Date.FormatStyle(date: .abbreviated, time: .omitted)
    let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
      guard let self else { return }
      var c = cell.defaultContentConfiguration()
      switch item {
      case .reading:
        c.text = "Reading Lists"
        c.image = UIImage(systemName: "list.number")
        c.secondaryText = "What to read, in which order"
        cell.accessories = [.disclosureIndicator()]
      case .folder(let f):
        c.text = f
        c.image = UIImage(systemName: "folder")
        c.secondaryText = "\(recents.list.filter { $0.folder == f }.count) papers"
        cell.accessories = [.disclosureIndicator()]
      case .paper(let id):
        let r = recents.list.first { $0.id == id }
        c.text = r?.name
        c.image = UIImage(systemName: r?.document == nil && r?.live == nil ? "doc.text" : "pencil.and.outline")
        c.secondaryText = r.map {
          "Opened \($0.openedAt.formatted(date)) · page \($0.page + 1)" + ($0.repository.map { " · reads \($0)" } ?? "")
            + ($0.document.map { " · edits \($0)" } ?? "") + ($0.live == nil ? "" : " · live slides")
        }
        let pin = UIImageView(image: UIImage(systemName: "pin.fill"))
        pin.tintColor = .secondaryLabel
        pin.accessibilityLabel = "Pinned"
        cell.accessories = [.multiselect()]
          + (r?.pinned == true ? [.customView(configuration: .init(customView: pin, placement: .trailing()))] : [])
      }
      c.secondaryTextProperties.color = .secondaryLabel
      cell.contentConfiguration = c
    }
    source = UICollectionViewDiffableDataSource(collectionView: collectionView) { cv, ip, item in
      cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: item)
    }
    collectionView.allowsMultipleSelectionDuringEditing = true
    collectionView.dragDelegate = self
    collectionView.dropDelegate = self
    collectionView.dragInteractionEnabled = !CommandLine.arguments.contains("-nodrag")   // UI tests of the rows' menu: see the log, 2026-12-25
    buttons = [
      UIBarButtonItem(title: "Open", primaryAction: UIAction { [weak self] _ in self?.pick() }),
      UIBarButtonItem(title: "Edit a Document", image: UIImage(systemName: "pencil.and.outline"),
                      primaryAction: UIAction { [weak self] _ in self?.showDocuments() }),
      UIBarButtonItem(title: "Sort", image: UIImage(systemName: "arrow.up.arrow.down"), menu: UIMenu(children: [
        UIDeferredMenuElement.uncached { [weak self] done in
          guard let self else { return done([]) }
          done([UIAction(title: "Recently Opened", state: byName ? .off : .on) { [weak self] _ in self?.byName = false },
                UIAction(title: "Name", state: byName ? .on : .off) { [weak self] _ in self?.byName = true }])
        },
      ])),
      UIBarButtonItem(title: "Select", image: UIImage(systemName: "checkmark.circle"),
                      primaryAction: UIAction { [weak self] _ in self?.setEditing(true, animated: true) }),
      UIBarButtonItem(title: "Settings", image: UIImage(systemName: "gearshape"), menu: UIMenu(children: [
        UIDeferredMenuElement.uncached { [weak self] done in
          guard let self else { return done([]) }
          let now = reader.shared?.lastPathComponent
            ?? (UserDefaults.standard.data(forKey: ReaderController.bookmarkKey) == nil ? "on this device only" : "not found")
          done([UIAction(title: "Chats Folder…", subtitle: now) { [weak self] _ in self?.pick(folder: true) }])
        },
      ])),
      CheatSheet.button(),
    ]
    showButtons()
    registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (me: LibraryController, _) in me.showButtons() }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    navigationController?.setNavigationBarHidden(false, animated: animated)   // the reader's tap may have hidden it
    reload()
  }

  /// Merges the shared folder's library first, so papers, names, folders, pins and removals from the other device show.
  func reload() {
    guard let source else { return }
    recents.sync { [weak self] in self?.reload() }
    var papers = recents.list.filter { $0.folder == folder }
    if byName { papers.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    let pinned = papers.filter { $0.pinned == true }, rest = papers.filter { $0.pinned != true }
    var snap = NSDiffableDataSourceSnapshot<Int, Item>()
    snap.appendSections([0])
    snap.appendItems(pinned.map { .paper($0.id) } + (folder == nil ? recents.folders.map(Item.folder) : [])
                     + rest.map { .paper($0.id) })
    let empty = snap.itemIdentifiers.isEmpty
    if folder == nil, !empty { snap.insertItems([.reading], beforeItem: snap.itemIdentifiers[0]) }
    snap.reconfigureItems(snap.itemIdentifiers)
    source.apply(snap, animatingDifferences: view.window != nil) { [weak self] in self?.showChosen() }
    if empty {
      var c = UIContentUnavailableConfiguration.empty()
      c.text = folder == nil ? "No PDFs yet" : "Empty folder"
      c.secondaryText = folder == nil ? "Tap Open, or open a PDF with Margin from Files or Mail." : nil
      if folder == nil {   // the lists may hold what has no PDF yet
        c.button = .plain()
        c.button.title = "Reading Lists"
        c.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.showLists() }
      }
      contentUnavailableConfiguration = c
    } else { contentUnavailableConfiguration = nil }
  }

  override func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
    if cv.isEditing { return showChosen() }
    cv.deselectItem(at: ip, animated: true)
    switch source.itemIdentifier(for: ip) {
    case .reading?: showLists()
    case .folder(let f)?:
      navigationController?.pushViewController(LibraryController(reader: reader, folder: f), animated: true)
    case .paper?:
      guard let r = paper(ip) else { return }
      reader.adjust = nil   // a reading list's page for a paper that did not open
      reader.open(r)
      navigationController?.pushViewController(reader, animated: true)
    case nil: break
    }
  }

  func paper(_ ip: IndexPath) -> Recent? {
    guard case .paper(let id)? = source.itemIdentifier(for: ip) else { return nil }
    return recents.list.first { $0.id == id }
  }

  // MARK: select several

  private var buttons: [UIBarButtonItem] = []
  private lazy var moveButton = UIBarButtonItem(title: "Move to", image: UIImage(systemName: "folder"), menu: UIMenu(children: [
    UIDeferredMenuElement.uncached { [weak self] done in done(self.map { $0.moveMenu($0.chosen).children } ?? []) },
  ]))
  private lazy var removeButton = UIBarButtonItem(title: "Remove", image: UIImage(systemName: "trash"), primaryAction: UIAction {
    [weak self] _ in self.map { $0.remove($0.chosen) }
  })

  var chosen: [Recent] { collectionView.isEditing ? (collectionView.indexPathsForSelectedItems ?? []).compactMap(paper) : [] }
  /// What a menu on `r` acts on: the whole selection if it is in it.
  func together(_ r: Recent) -> [Recent] { chosen.contains { $0.id == r.id } ? chosen : [r] }

  func showChosen() { moveButton.isEnabled = !chosen.isEmpty; removeButton.isEnabled = !chosen.isEmpty }

  override func setEditing(_ on: Bool, animated: Bool) {
    super.setEditing(on, animated: animated)
    collectionView.isEditing = on
    showButtons()
    showChosen()
  }
  /// In a narrow window what does not fit goes behind "…", from the right: there Settings and the cheat sheet, not Open (as in the reader).
  func showButtons() {
    navigationItem.rightBarButtonItems = isEditing ? [
      UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.setEditing(false, animated: true) }),
      removeButton, moveButton,
    ] : traitCollection.horizontalSizeClass == .compact ? buttons.reversed() : buttons
  }

  /// Two fingers drawn down the list on the iPad, ⌘ or ⇧ click on the Mac.
  override func collectionView(_ cv: UICollectionView, shouldBeginMultipleSelectionInteractionAt ip: IndexPath) -> Bool { paper(ip) != nil }
  override func collectionView(_ cv: UICollectionView, didBeginMultipleSelectionInteractionAt ip: IndexPath) { setEditing(true, animated: true) }
  override func collectionView(_ cv: UICollectionView, shouldSelectItemAt ip: IndexPath) -> Bool { !cv.isEditing || paper(ip) != nil }
  override func collectionView(_ cv: UICollectionView, didDeselectItemAt ip: IndexPath) { showChosen() }

  // MARK: drag onto a folder

  func collectionView(_ cv: UICollectionView, itemsForBeginning session: UIDragSession, at ip: IndexPath) -> [UIDragItem] {
    guard let r = paper(ip) else { return [] }
    return together(r).map { r in
      let item = UIDragItem(itemProvider: NSItemProvider(object: r.id as NSString))   // no other app gets it: see below
      item.localObject = r
      return item
    }
  }

  func collectionView(_ cv: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool { true }

  /// The folder under the finger; only a paper of this list can go there.
  private func target(_ session: UIDropSession) -> String? {
    guard session.localDragSession?.items.first?.localObject is Recent,
          let ip = collectionView.indexPathForItem(at: session.location(in: collectionView)),
          case .folder(let f)? = source.itemIdentifier(for: ip) else { return nil }
    return f
  }

  func collectionView(_ cv: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                      withDestinationIndexPath ip: IndexPath?) -> UICollectionViewDropProposal {
    target(session) == nil ? UICollectionViewDropProposal(operation: .cancel)
      : UICollectionViewDropProposal(operation: .move, intent: .insertIntoDestinationIndexPath)   // this one highlights the row
  }

  func collectionView(_ cv: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
    guard let f = target(coordinator.session) else { return }
    change(coordinator.items.compactMap { $0.dragItem.localObject as? Recent }) { $0.folder = f }
  }

  // MARK: pin, rename, move, remove

  override func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt ips: [IndexPath],
                               point: CGPoint) -> UIContextMenuConfiguration? {
    guard let ip = ips.first, let item = source.itemIdentifier(for: ip), item != .reading else { return nil }
    return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
      guard let self else { return nil }
      switch item {
      case .reading: return nil
      case .folder(let f):
        return UIMenu(children: [
          UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.askName("Rename Folder", f) { new in self?.refile(from: f, to: new) }
          },
          UIAction(title: "Remove Folder", subtitle: "Its papers stay in the library",
                   image: UIImage(systemName: "folder.badge.minus")) { [weak self] _ in self?.refile(from: f, to: nil) },
        ])
      case .paper:
        guard let r = paper(ip) else { return nil }
        let rs = together(r), one = rs.count == 1, pinned = rs.allSatisfy { $0.pinned == true }
        return UIMenu(children: [
          UIAction(title: pinned ? "Unpin" : "Pin", image: UIImage(systemName: pinned ? "pin.slash" : "pin")) { [weak self] _ in
            self?.change(rs) { $0.pinned = pinned ? nil : true }
          },
        ] + (!one ? [] : [
          UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.askName("Rename", r.name) { new in self?.change(rs) { $0.name = new } }
          },
        ]) + [moveMenu(rs), readingMenu(rs)] + (one ? [repositoryMenu(r)] : []) + [
          UIAction(title: one ? "Remove from Library" : "Remove \(rs.count) from Library", image: UIImage(systemName: "trash"),
                   attributes: .destructive) { [weak self] _ in self?.remove(rs) },
        ])
      }
    })
  }

  /// Where papers of this list can go: the menu's and the swipe's choices.
  func moves(_ rs: [Recent]) -> [(title: String, icon: String, go: () -> Void)] {
    recents.folders.filter { $0 != folder }.map { f in (f, "folder", { [weak self] in self?.change(rs) { $0.folder = f } }) }
      + (folder == nil ? [] : [("Out of \(folder!)", "arrow.up.left", { [weak self] in self?.change(rs) { $0.folder = nil } })])
      + [("New Folder…", "folder.badge.plus", { [weak self] in
        self?.askName("New Folder", "") { f in self?.change(rs) { $0.folder = f } }
      })]
  }

  func moveMenu(_ rs: [Recent]) -> UIMenu {
    UIMenu(title: "Move to", image: UIImage(systemName: "folder"), children: moves(rs).map { m in
      UIAction(title: m.title, image: UIImage(systemName: m.icon)) { _ in m.go() }
    })
  }

  // MARK: reading lists

  func showLists() {
    let v = ReadingListsView(store: { [reader] in reader.lists }, open: { [weak self] l in self?.show(l) })
    navigationController?.pushViewController(ReadingListController(rootView: v), animated: true)
  }

  func show(_ l: ReadingList) {
    let v = ReadingListView(id: l.id, store: { [reader] in reader.lists }, library: { [reader] in reader.recents.list },
                            open: { [weak self] i in self?.open(i) })
    navigationController?.pushViewController(ReadingListController(rootView: v), animated: true)
  }

  /// The item's paper, at the first page written down, if there is one.
  func open(_ i: ReadingItem) {
    guard let r = recents.list.first(where: { $0.id == i.paper }), navigationController?.topViewController !== reader else { return }
    reader.adjust = firstPage(i.pages).map { p in { if $0.id == r.id { $0.page = p; $0.y = 0 } } }
    reader.open(r)
    navigationController?.pushViewController(reader, animated: true)
  }

  func readingMenu(_ rs: [Recent]) -> UIMenu {
    UIMenu(title: "Add to Reading List", image: UIImage(systemName: "list.number"), children: [
      UIDeferredMenuElement.uncached { [weak self] done in
        guard let self else { return done([]) }
        done(reader.lists.load().map { l in UIAction(title: l.name) { [weak self] _ in self?.add(rs, to: l) } }
          + [UIAction(title: "New List…", image: UIImage(systemName: "plus")) { [weak self] _ in
            self?.askName("New Reading List", "") { name in
              guard let self else { return }
              let l = ReadingList(name: name)
              do { try self.reader.lists.save(l); self.add(rs, to: l) } catch { self.notSaved(error) }
            }
          }])
      },
    ])
  }

  /// One paper asks for its pages and the note; several go in as they are.
  func add(_ rs: [Recent], to l: ReadingList) {
    let items = rs.map { ReadingItem(paper: $0.id, title: $0.name) }
    guard items.count == 1 else {
      do { try reader.lists.update(l.id) { $0.items += items } } catch { notSaved(error) }
      return
    }
    present(UIHostingController(rootView: ReadingItemForm(item: items[0], papers: recents.list) { [reader] i in
      try reader.lists.update(l.id) { $0.items.append(i) }
    }), animated: true)
  }

  func notSaved(_ error: Error) {
    let a = UIAlertController(title: "The reading list was not saved", message: error.localizedDescription, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default))
    present(a, animated: true)
  }

  /// The repository Claude may read when this paper is asked about, from the relay's list, asked for when the menu opens.
  func repositoryMenu(_ r: Recent) -> UIMenu {
    let list = UIDeferredMenuElement.uncached { [weak self] done in
      Task { @MainActor in
        guard let relay = ReaderController.relay,
              let names = try? await repositories(base: relay, session: ReaderController.session) else {
          return done([UIAction(title: "The relay did not answer", attributes: .disabled) { _ in }])
        }
        done(names.map { n in
          UIAction(title: n, state: r.repository == n ? .on : .off) { [weak self] _ in self?.change([r]) { $0.repository = n } }
        })
      }
    }
    let none = UIAction(title: "None", state: r.repository == nil ? .on : .off) { [weak self] _ in
      self?.change([r]) { $0.repository = nil }
    }
    return UIMenu(title: "Repository", image: UIImage(systemName: "books.vertical"), children: [none, list])
  }

  /// One of these opens in edit mode, a deck as live slides.
  func showDocuments() {
    func go(_ open: @escaping (ReaderController) -> Void) {
      dismiss(animated: true) { [self] in
        guard navigationController?.topViewController !== reader else { return }   // a double click
        open(reader)
        navigationController?.pushViewController(reader, animated: true)
      }
    }
    let sheet = UIHostingController(rootView: DocumentSheet(
      decks: ReaderController.canBeLive ? LiveFolder.all(in: LiveDeck.root) : [], library: recents.list,
      close: { [weak self] in self?.dismiss(animated: true) },
      openDeck: { id in go { $0.openLive(id) } },
      open: { d in go { $0.openDocument(d.path, name: d.name) } }))
    sheet.modalPresentationStyle = .formSheet
    present(sheet, animated: true)
  }

  func change(_ rs: [Recent], _ edit: (inout Recent) -> Void) {
    for r in rs { recents.update(r.id, edit) }
    reload()
  }

  /// Renames a folder (`to` a name) or removes it (`to` nil): it is only a label on its papers.
  func refile(from: String, to: String?) {
    for r in recents.list where r.folder == from { recents.update(r.id) { $0.folder = to } }
    reload()
  }

  /// A copy kept by the app (from Mail) is deleted with its entry, so that one asks first; so do several at once. The chats stay.
  func remove(_ rs: [Recent]) {
    let copies = rs.compactMap(\.ownFile), one = rs.count == 1
    func go() {
      for f in copies { try? FileManager.default.removeItem(at: ReaderController.documents.appendingPathComponent(f)) }
      for r in rs { recents.remove(r.id) }
      reload()
    }
    if one, copies.isEmpty { return go() }
    let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Margin"
    let a = UIAlertController(title: one ? "Remove \(rs[0].name)?" : "Remove \(rs.count) papers?",
                              message: one ? "This deletes \(app)'s copy of the PDF."
                                : copies.isEmpty ? "The PDFs themselves stay where they are."
                                : "This deletes \(app)'s own copies of the PDFs (\(copies.count) of \(rs.count)).",
                              preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    a.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in go() })
    present(a, animated: true)
  }

  func swipeLeft(_ ip: IndexPath) -> UISwipeActionsConfiguration? {
    if case .folder(let f)? = source.itemIdentifier(for: ip) {
      let c = UISwipeActionsConfiguration(actions: [swipe("Remove Folder", .systemGray) { [weak self] in self?.refile(from: f, to: nil) }])
      c.performsFirstActionWithFullSwipe = false   // a long swipe by mistake would scatter its papers, with no undo
      return c
    }
    guard let r = paper(ip) else { return nil }
    return UISwipeActionsConfiguration(actions: [
      UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in self?.remove([r]); done(true) },
    ])
  }

  func swipeRight(_ ip: IndexPath) -> UISwipeActionsConfiguration? {
    if case .folder(let f)? = source.itemIdentifier(for: ip) {
      return UISwipeActionsConfiguration(actions: [swipe("Rename", .systemBlue) { [weak self] in
        self?.askName("Rename Folder", f) { new in self?.refile(from: f, to: new) }
      }])
    }
    guard let r = paper(ip) else { return nil }
    let pinned = r.pinned == true
    return UISwipeActionsConfiguration(actions: [
      swipe("Move to…", .systemBlue) { [weak self] in
        guard let self else { return }
        let a = UIAlertController(title: "Move \(r.name) to", message: nil, preferredStyle: .actionSheet)
        for m in moves([r]) { a.addAction(UIAlertAction(title: m.title, style: .default) { _ in m.go() }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = collectionView.cellForItem(at: ip) ?? collectionView
        present(a, animated: true)
      },
      swipe(pinned ? "Unpin" : "Pin", .systemOrange) { [weak self] in self?.change([r]) { $0.pinned = pinned ? nil : true } },
    ])
  }

  func swipe(_ title: String, _ color: UIColor, _ go: @escaping () -> Void) -> UIContextualAction {
    let a = UIContextualAction(style: .normal, title: title) { _, _, done in go(); done(true) }
    a.backgroundColor = color
    return a
  }

  func askName(_ title: String, _ name: String, then: @escaping (String) -> Void) {
    let a = UIAlertController(title: title, message: nil, preferredStyle: .alert)
    a.addTextField { $0.text = name; $0.clearButtonMode = .whileEditing; $0.autocapitalizationType = .words }
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    a.addAction(UIAlertAction(title: "Save", style: .default) { _ in
      let new = a.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if !new.isEmpty { then(new) }
    })
    present(a, animated: true)
  }

  // MARK: open

  /// A PDF to read, or (`folder`) the folder chats are shared through: pick the same iCloud Drive folder on each device.
  func pick(folder: Bool = false) {
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [folder ? .folder : .pdf])
    picker.delegate = self
    if folder { folderPicker = picker }
    present(picker, animated: true)
  }
  weak var folderPicker: UIDocumentPickerViewController?

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { return }
    if controller == folderPicker {
      do { try reader.share(url) } catch {
        let a = UIAlertController(title: "Could not use \(url.lastPathComponent)", message: error.localizedDescription,
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
      }
      return
    }
    reader.open(url, inPlace: true)
    navigationController?.pushViewController(reader, animated: true)
  }
}
