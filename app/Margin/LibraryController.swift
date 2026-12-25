import UIKit
import MarginCore

/// The first screen: every PDF opened, pinned ones first, then last opened first (or by name), in folders. A name and a folder are the
/// library's own labels: the file itself is never renamed or moved. The same controller with `folder` set shows one
/// folder; the top level shows the folders first.
final class LibraryController: UICollectionViewController, UIDocumentPickerDelegate {
  enum Item: Hashable { case folder(String), paper(String) }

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
    list.trailingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipe(ip) }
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
        cell.accessories = r?.pinned == true ? [.customView(configuration: .init(customView: pin, placement: .trailing()))] : []
      }
      c.secondaryTextProperties.color = .secondaryLabel
      cell.contentConfiguration = c
    }
    source = UICollectionViewDiffableDataSource(collectionView: collectionView) { cv, ip, item in
      cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: item)
    }
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(title: "Open", primaryAction: UIAction { [weak self] _ in self?.pick() }),
      UIBarButtonItem(title: "Edit a Document", image: UIImage(systemName: "pencil.and.outline"), menu: UIMenu(title: "Edit a Document", children: [
        documentList(),
      ])),
      UIBarButtonItem(title: "Sort", image: UIImage(systemName: "arrow.up.arrow.down"), menu: UIMenu(children: [
        UIDeferredMenuElement.uncached { [weak self] done in
          guard let self else { return done([]) }
          done([UIAction(title: "Recently Opened", state: byName ? .off : .on) { [weak self] _ in self?.byName = false },
                UIAction(title: "Name", state: byName ? .on : .off) { [weak self] _ in self?.byName = true }])
        },
      ])),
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
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    navigationController?.setNavigationBarHidden(false, animated: animated)   // the reader's tap may have hidden it
    reload()
  }

  /// Merges the shared folder's library first, so papers, names, folders, pins and removals from the other device show.
  func reload() {
    guard let source else { return }
    recents.sync()
    var papers = recents.list.filter { $0.folder == folder }
    if byName { papers.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    let pinned = papers.filter { $0.pinned == true }, rest = papers.filter { $0.pinned != true }
    var snap = NSDiffableDataSourceSnapshot<Int, Item>()
    snap.appendSections([0])
    snap.appendItems(pinned.map { .paper($0.id) } + (folder == nil ? recents.folders.map(Item.folder) : [])
                     + rest.map { .paper($0.id) })
    snap.reconfigureItems(snap.itemIdentifiers)
    source.apply(snap, animatingDifferences: view.window != nil)
    if snap.itemIdentifiers.isEmpty {
      var c = UIContentUnavailableConfiguration.empty()
      c.text = folder == nil ? "No PDFs yet" : "Empty folder"
      c.secondaryText = folder == nil ? "Tap Open, or open a PDF with Margin from Files or Mail." : nil
      contentUnavailableConfiguration = c
    } else { contentUnavailableConfiguration = nil }
  }

  override func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
    cv.deselectItem(at: ip, animated: true)
    switch source.itemIdentifier(for: ip) {
    case .folder(let f)?:
      navigationController?.pushViewController(LibraryController(reader: reader, folder: f), animated: true)
    case .paper(let id)?:
      guard let r = recents.list.first(where: { $0.id == id }) else { return }
      reader.open(r)
      navigationController?.pushViewController(reader, animated: true)
    case nil: break
    }
  }

  // MARK: pin, rename, move, remove

  override func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt ips: [IndexPath],
                               point: CGPoint) -> UIContextMenuConfiguration? {
    guard let ip = ips.first, let item = source.itemIdentifier(for: ip) else { return nil }
    return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
      guard let self else { return nil }
      switch item {
      case .folder(let f):
        return UIMenu(children: [
          UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.askName("Rename Folder", f) { new in self?.refile(from: f, to: new) }
          },
          UIAction(title: "Remove Folder", subtitle: "Its papers stay in the library",
                   image: UIImage(systemName: "folder.badge.minus")) { [weak self] _ in self?.refile(from: f, to: nil) },
        ])
      case .paper(let id):
        guard let r = recents.list.first(where: { $0.id == id }) else { return nil }
        let pinned = r.pinned == true
        return UIMenu(children: [
          UIAction(title: pinned ? "Unpin" : "Pin", image: UIImage(systemName: pinned ? "pin.slash" : "pin")) { [weak self] _ in
            self?.change(id) { $0.pinned = pinned ? nil : true }
          },
          UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.askName("Rename", r.name) { new in self?.change(id) { $0.name = new } }
          },
          moveMenu(r),
          repositoryMenu(r),
          UIAction(title: "Remove from Library", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.remove(r)
          },
        ])
      }
    })
  }

  func moveMenu(_ r: Recent) -> UIMenu {
    let folders = recents.folders.filter { $0 != r.folder }.map { f in
      UIAction(title: f, image: UIImage(systemName: "folder")) { [weak self] _ in self?.change(r.id) { $0.folder = f } }
    }
    let out = r.folder == nil ? [] : [UIAction(title: "Out of \(r.folder!)", image: UIImage(systemName: "arrow.up.left")) {
      [weak self] _ in self?.change(r.id) { $0.folder = nil }
    }]
    let new = UIAction(title: "New Folder…", image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
      self?.askName("New Folder", "") { f in self?.change(r.id) { $0.folder = f } }
    }
    return UIMenu(title: "Move to", image: UIImage(systemName: "folder"), children: folders + out + [new])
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
          UIAction(title: n, state: r.repository == n ? .on : .off) { [weak self] _ in self?.change(r.id) { $0.repository = n } }
        })
      }
    }
    let none = UIAction(title: "None", state: r.repository == nil ? .on : .off) { [weak self] _ in
      self?.change(r.id) { $0.repository = nil }
    }
    return UIMenu(title: "Repository", image: UIImage(systemName: "books.vertical"), children: [none, list])
  }

  /// The live decks first (a Claude Code session on this Mac edits them), then the documents Claude may edit, from the
  /// relay's list, asked for when the menu opens. One of those opens in edit mode.
  func documentList() -> UIMenuElement {
    UIDeferredMenuElement.uncached { [weak self] done in
      let decks = !ReaderController.canBeLive ? [] : LiveFolder.all(in: LiveDeck.root).map { id, info in
        UIAction(title: documentName(info.main), subtitle: LiveDeck.hears(info) ? "Live now" : "Not live: the last build",
                 image: UIImage(systemName: "dot.radiowaves.left.and.right")) { [weak self] _ in
          guard let self else { return }
          reader.openLive(id)
          navigationController?.pushViewController(reader, animated: true)
        }
      }
      let done = { (rest: [UIMenuElement]) in
        done(decks.isEmpty ? rest : [UIMenu(options: .displayInline, children: decks), UIMenu(options: .displayInline, children: rest)])
      }
      Task { @MainActor in
        guard let relay = ReaderController.relay,
              let all = try? await EditRelay(base: relay, session: ReaderController.session).documents() else {
          return done([UIAction(title: "The relay did not answer", attributes: .disabled) { _ in }])
        }
        if all.isEmpty { return done([UIAction(title: "The relay has no documents to edit", attributes: .disabled) { _ in }]) }
        done(all.map { d in
          UIAction(title: documentName(d), subtitle: d) { [weak self] _ in
            guard let self else { return }
            reader.openDocument(d, name: recents.list.first { $0.document == d }?.name)
            navigationController?.pushViewController(reader, animated: true)
          }
        })
      }
    }
  }

  func change(_ id: String, _ edit: (inout Recent) -> Void) {
    recents.update(id, edit)
    reload()
  }

  /// Renames a folder (`to` a name) or removes it (`to` nil): it is only a label on its papers.
  func refile(from: String, to: String?) {
    for r in recents.list where r.folder == from { recents.update(r.id) { $0.folder = to } }
    reload()
  }

  /// A copy kept by the app (from Mail) is deleted with its entry, so that one asks first. Its chats stay.
  func remove(_ r: Recent) {
    func go() {
      if let f = r.ownFile { try? FileManager.default.removeItem(at: ReaderController.documents.appendingPathComponent(f)) }
      recents.remove(r.id)
      reload()
    }
    guard r.ownFile != nil else { return go() }
    let a = UIAlertController(title: "Remove \(r.name)?", message: "This deletes \(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Margin")'s copy of the PDF.",
                              preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    a.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in go() })
    present(a, animated: true)
  }

  func swipe(_ ip: IndexPath) -> UISwipeActionsConfiguration? {
    guard case .paper(let id)? = source.itemIdentifier(for: ip), let r = recents.list.first(where: { $0.id == id })
    else { return nil }
    return UISwipeActionsConfiguration(actions: [
      UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in self?.remove(r); done(true) },
    ])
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
