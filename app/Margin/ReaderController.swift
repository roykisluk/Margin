import UIKit
import UIKit.UIGestureRecognizerSubclass
import PDFKit
import UniformTypeIdentifiers
import MarginCore

/// The PDF, its opening and place, and the two ways to mark a question: Ask Claude in the selection's menu, or a box
/// (the Pencil always draws one; a finger draws one after the Box button).
final class ReaderController: UIViewController, UIGestureRecognizerDelegate {
  let pdfView = PDFView()
  let thumbs = PDFThumbnailView()
  let note = UILabel()
  let recents = Recents()
  var current: Recent?
  var scoped: URL?                 // an in-place file: its access stays open while it is shown (PDFKit reads lazily)
  var scrolling: NSKeyValueObservation?
  var saveSoon: DispatchWorkItem?
  let pencilPan = BoxPan()
  let fingerPan = BoxPan()
  let boxView = UIView()
  let marks = PageMarks()
  lazy var sidebar = Sidebar(marks: marks)
  lazy var sideWidth = sidebar.widthAnchor.constraint(equalToConstant: 0)
  lazy var boxItem = UIBarButtonItem(title: "Box", primaryAction: UIAction { [weak self] _ in self?.boxMode.toggle() })

  /// Box mode: one finger draws the next box, two fingers scroll and pinch. It turns itself off after a box.
  var boxMode = false {
    didSet {
      assert(scrollPan != nil, "PDFKit's scroll view moved: two fingers would not scroll in Box mode")
      fingerPan.isEnabled = boxMode
      scrollPan?.minimumNumberOfTouches = boxMode ? 2 : 1
      boxItem.isSelected = boxMode
    }
  }

  // ponytail: PDFKit's own scroll view, found by type; PDFView has no API for it. Recheck after each iPadOS update.
  var scrollPan: UIPanGestureRecognizer? {
    (pdfView.subviews.first { $0 is UIScrollView } as? UIScrollView)?.panGestureRecognizer
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    pdfView.autoScales = true
    pdfView.displayMode = .singlePageContinuous
    pdfView.isFindInteractionEnabled = true
    pdfView.pageOverlayViewProvider = marks
    NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdfView, queue: .main) { [weak self] _ in
      guard let self else { return }
      marks.scale = pdfView.scaleFactor
    }
    marks.onOpen = { [weak self] id, page in
      guard let self, let pdf = current?.id, let q = store.load(pdf).first(where: { $0.id == id }) else { return }
      preview(q, page)
    }
    sidebar.isHidden = true
    sidebar.onPick = { [weak self] q in
      guard let self, let page = pdfView.document?.page(at: q.page) else { return }
      pdfView.go(to: page)
      marks.onOpen(q.id, page)
    }
    marks.onChange = { [weak self] in self?.sidebar.reload() }
    for v in [sidebar, pdfView] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
    NSLayoutConstraint.activate([
      sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor), sideWidth,
      sidebar.topAnchor.constraint(equalTo: view.topAnchor), sidebar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      pdfView.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor), pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      pdfView.topAnchor.constraint(equalTo: view.topAnchor), pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    for (g, types) in [(pencilPan, [UITouch.TouchType.pencil]), (fingerPan, [.direct, .indirectPointer])] {
      g.allowedTouchTypes = types.map { $0.rawValue as NSNumber }
      g.maximumNumberOfTouches = 1
      g.addTarget(self, action: #selector(drawBox))
      pdfView.addGestureRecognizer(g)
    }
    fingerPan.isEnabled = false
    boxView.layer.borderColor = UIColor.systemBlue.cgColor
    boxView.layer.borderWidth = 2
    boxView.backgroundColor = .systemBlue.withAlphaComponent(0.08)
    boxView.isUserInteractionEnabled = false
    boxView.isHidden = true
    pdfView.addSubview(boxView)

    thumbs.pdfView = pdfView
    thumbs.layoutMode = .horizontal
    thumbs.thumbnailSize = CGSize(width: 44, height: 58)
    thumbs.backgroundColor = .secondarySystemBackground
    thumbs.isHidden = true
    note.numberOfLines = 0
    note.textAlignment = .center
    note.textColor = .secondaryLabel
    note.accessibilityIdentifier = "note"
    for v in [thumbs, note] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
    let g = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      thumbs.leadingAnchor.constraint(equalTo: g.leadingAnchor), thumbs.trailingAnchor.constraint(equalTo: g.trailingAnchor),
      thumbs.bottomAnchor.constraint(equalTo: g.bottomAnchor), thumbs.heightAnchor.constraint(equalToConstant: 76),
      note.centerXAnchor.constraint(equalTo: g.centerXAnchor), note.centerYAnchor.constraint(equalTo: g.centerYAnchor),
      note.widthAnchor.constraint(lessThanOrEqualTo: g.widthAnchor, multiplier: 0.7),
    ])

    // A tap on the page hides or shows the bars, unless it is the tap that clears a selection.
    let tap = UITapGestureRecognizer(target: self, action: #selector(toggleBars))
    tap.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
    tap.delegate = self
    pdfView.addGestureRecognizer(tap)

    navigationItem.leftItemsSupplementBackButton = true
    navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Questions", image: UIImage(systemName: "list.bullet"),
                                                       primaryAction: UIAction { [weak self] _ in self?.toggleSidebar() })
    navigationItem.rightBarButtonItems = [
      boxItem,
      UIBarButtonItem(title: "Find", image: UIImage(systemName: "magnifyingglass"), primaryAction: UIAction { [weak self] _ in
        self?.pdfView.findInteraction.presentFindNavigator(showingReplace: false)
      }),
      UIBarButtonItem(title: "Pages", image: UIImage(systemName: "square.grid.3x1.below.line.grid.1x2"),
                      primaryAction: UIAction { [weak self] _ in self?.thumbs.isHidden.toggle() }),
    ]
  }

  /// Back to the library: keep the place, and show nothing of this PDF the next time the reader is pushed.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    savePlace()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    guard isMovingFromParent else { return }
    current = nil
    marks.questions = []
    pdfView.document = nil
    title = nil
  }

  /// Shows or hides this PDF's questions on the left; the page stays where it was.
  func toggleSidebar() {
    savePlace()
    sidebar.isHidden.toggle()
    sideWidth.constant = sidebar.isHidden ? 0 : 300
    view.layoutIfNeeded()
    if let id = current?.id, let r = recents.list.first(where: { $0.id == id }) { restore(r) }
  }

  // MARK: bars

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { !(touch.view is PageMarks.Mark) }

  func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    !boxMode && (pdfView.currentSelection?.string ?? "").isEmpty
  }

  @objc func toggleBars() {
    guard let nav = navigationController else { return }
    let hide = !nav.isNavigationBarHidden
    nav.setNavigationBarHidden(hide, animated: true)
    if hide { thumbs.isHidden = true }
    setNeedsStatusBarAppearanceUpdate()
  }

  override var prefersStatusBarHidden: Bool { navigationController?.isNavigationBarHidden ?? false }

  // MARK: opening

  static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

  /// Every way in ends here. A copy handed over (Mail; `inPlace` false) moves into the app's documents; a file opened
  /// in place is remembered by bookmark.
  func open(_ url: URL, inPlace: Bool) {
    if inPlace {
      let ok = url.startAccessingSecurityScopedResource()
      load(url, name: Self.name(url), bookmark: try? url.bookmarkData(), ownFile: nil, scoped: ok)
    } else {
      let fm = FileManager.default
      var dest = Self.documents.appendingPathComponent(url.lastPathComponent)
      var n = 2
      while fm.fileExists(atPath: dest.path) {
        dest = Self.documents.appendingPathComponent("\(Self.name(url)) \(n).pdf"); n += 1
      }
      do { try fm.moveItem(at: url, to: dest) } catch {
        do { try fm.copyItem(at: url, to: dest) } catch { return say("Could not keep a copy of \(Self.name(url)).") }
      }
      load(dest, name: Self.name(dest), bookmark: nil, ownFile: dest.lastPathComponent, scoped: false)
    }
  }

  func open(_ r: Recent) {
    if let f = r.ownFile {
      let url = Self.documents.appendingPathComponent(f)
      guard FileManager.default.fileExists(atPath: url.path) else { return gone(r) }
      load(url, name: r.name, bookmark: nil, ownFile: f, scoped: false, from: r)
    } else if let b = r.bookmark {
      var stale = false
      guard let url = try? URL(resolvingBookmarkData: b, bookmarkDataIsStale: &stale) else { return gone(r) }
      let ok = url.startAccessingSecurityScopedResource()
      load(url, name: r.name, bookmark: stale ? (try? url.bookmarkData()) ?? b : b, ownFile: nil, scoped: ok, from: r)
    } else { gone(r) }
  }

  static func name(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

  /// Reads through `NSFileCoordinator`, off the main thread: a file still in iCloud downloads first.
  func load(_ url: URL, name: String, bookmark: Data?, ownFile: String?, scoped ok: Bool, from: Recent? = nil) {
    let downloading = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?
      .ubiquitousItemDownloadingStatus.map { $0 != .current } ?? false
    if downloading { say("Downloading \(name)…") }
    DispatchQueue.global(qos: .userInitiated).async {
      var doc: PDFDocument?, data: Data?, err: NSError?, id: String?
      NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
        doc = PDFDocument(url: u)
        data = try? Data(contentsOf: u, options: .mappedIfSafe)
        // A PDF without its own ID is hashed: here, not on the main thread. A locked one waits for its password.
        if let doc, let data, !doc.isLocked { id = pdfID(doc.documentRef!, data: data) }
      }
      DispatchQueue.main.async { [self] in
        guard let doc, let data else {
          if ok { url.stopAccessingSecurityScopedResource() }
          if let from { return gone(from) }
          return say("Could not open \(name).")
        }
        unlock(doc, name: name) { [self] in
          let id = id ?? pdfID(doc.documentRef!, data: data)
          if let old = recents.list.first(where: { $0.id == id })?.ownFile, old != ownFile {   // one copy is enough
            try? FileManager.default.removeItem(at: Self.documents.appendingPathComponent(old))
          }
          if let s = scoped, s != url { s.stopAccessingSecurityScopedResource() }
          scoped = ok ? url : nil
          let r = recents.opened(Recent(id: id, name: name, bookmark: bookmark, ownFile: ownFile))
          show(doc, title: r.name)
          current = r
          marks.questions = store.load(id)
          restore(r)
        }
      }
    }
  }

  /// A password-protected PDF asks until it opens or the person cancels.
  func unlock(_ doc: PDFDocument, name: String, then: @escaping () -> Void) {
    guard doc.isLocked else { return then() }
    let a = UIAlertController(title: "\(name) is locked", message: "Enter its password.", preferredStyle: .alert)
    a.addTextField { $0.isSecureTextEntry = true; $0.accessibilityIdentifier = "password" }
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [self] _ in say("\(name) is locked.") })
    a.addAction(UIAlertAction(title: "Open", style: .default) { [self] _ in
      doc.unlock(withPassword: a.textFields?.first?.text ?? "")
      unlock(doc, name: name, then: then)
    })
    present(a, animated: true)
  }

  /// A file that is gone: say so, drop it from the library and go back there.
  func gone(_ r: Recent) {
    recents.remove(r.id)
    let a = UIAlertController(title: "\(r.name) was moved or deleted", message: nil, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default) { [self] _ in navigationController?.popViewController(animated: true) })
    DispatchQueue.main.async { [self] in present(a, animated: true) }
  }

  func say(_ text: String) {
    note.text = text
    note.isHidden = false
  }

  func show(_ doc: PDFDocument, title: String) {
    savePlace()
    current = nil
    note.isHidden = true
    pdfView.document = doc
    marks.scale = pdfView.scaleFactor
    self.title = title
    // The Pencil draws boxes; it never scrolls.
    scrollPan?.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { $0.rawValue as NSNumber }
    // ponytail: PDFKit's double tap (zoom), found by type in its views; it would also hide the bars. Recheck after
    // iPadOS updates (`testDoubleTapKeepsBars`).
    if let tap = pdfView.gestureRecognizers?.first(where: { $0.delegate === self }) {
      func doubleTaps(_ v: UIView) -> [UIGestureRecognizer] {
        (v.gestureRecognizers ?? []).filter { ($0 as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 }
          + v.subviews.flatMap(doubleTaps)
      }
      doubleTaps(pdfView).forEach { tap.require(toFail: $0) }
    }
    scrolling = (pdfView.subviews.first { $0 is UIScrollView } as? UIScrollView)?.observe(\.contentOffset) { [weak self] _, _ in
      DispatchQueue.main.async { self?.placeChanged() }
    }
  }

  // MARK: place

  /// Saved 1 s after scrolling stops, and when the app goes to the background.
  func placeChanged() {
    saveSoon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.savePlace() }
    saveSoon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    #if DEBUG
    _ = marksProbe
    placeLabel.text = place().map { String(format: "%d %.0f %.2f", $0.page, $0.y, $0.scale) }
    #endif
  }

  /// The page under the top of the view (below the bars) and how far down it the view starts, in the page's points as
  /// shown, so a turned page works too. Measured from the page's frame, not with `currentDestination` and
  /// `go(to: PDFDestination)`: those two did not give back the same place.
  func place() -> (page: Int, y: Double, scale: Double)? {
    let top = pdfView.safeAreaInsets.top
    guard let doc = pdfView.document, let page = pdfView.page(for: CGPoint(x: pdfView.bounds.midX, y: top), nearest: true)
    else { return nil }
    let frame = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
    let fit = abs(pdfView.scaleFactor - pdfView.scaleFactorForSizeToFit) < 0.01
    return (doc.index(for: page), Double((top - frame.minY) / pdfView.scaleFactor), fit ? 0 : Double(pdfView.scaleFactor))
  }

  func savePlace() {
    guard let id = current?.id, let p = place() else { return }
    recents.update(id) { $0.page = p.page; $0.y = p.y; $0.scale = p.scale }
  }

  /// The scale first: changing it moves the page. Fit (0) keeps `autoScales`, so a rotation still fits the width.
  func restore(_ r: Recent) {
    guard let page = pdfView.document?.page(at: r.page), let sv = scrollPan?.view as? UIScrollView else { return }
    view.layoutIfNeeded()
    if r.scale > 0 { pdfView.scaleFactor = CGFloat(r.scale) } else { pdfView.autoScales = true }
    pdfView.go(to: page)
    pdfView.layoutIfNeeded()
    let frame = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
    sv.contentOffset.y += frame.minY + CGFloat(r.y) * pdfView.scaleFactor - pdfView.safeAreaInsets.top
  }

  // MARK: Ask Claude in the selection's menu

  override func buildMenu(with builder: UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard builder.system == .context else { return }
    builder.insertChild(UIMenu(options: .displayInline, children: [
      UICommand(title: "Ask Claude", image: UIImage(systemName: "sparkles"), action: #selector(askSelection)),
    ]), atStartOfMenu: .root)
  }

  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    if action == #selector(askSelection) { return !(pdfView.currentSelection?.string ?? "").isEmpty }
    return super.canPerformAction(action, withSender: sender)
  }

  @objc func askSelection() {
    guard let sel = pdfView.currentSelection, let page = sel.pages.first else { return }
    ask(page, pdfView.convert(sel.bounds(for: page), from: page), text: sel.string ?? "")
  }

  // MARK: a box, by Pencil or (in Box mode) by finger

  /// A pan that remembers where the touch landed: a pan begins only after some movement, and its translation then
  /// counts from there, so the box would lose its first 10 points or so.
  final class BoxPan: UIPanGestureRecognizer {
    var start = CGPoint.zero
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      if numberOfTouches == 0, let t = touches.first { start = t.location(in: view) }
      super.touchesBegan(touches, with: event)
    }
  }

  @objc func drawBox(_ g: BoxPan) {
    let p = g.location(in: pdfView), s = g.start
    switch g.state {
    case .began:
      boxView.isHidden = false
      fallthrough
    case .changed:
      boxView.frame = CGRect(x: min(p.x, s.x), y: min(p.y, s.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
    case .ended:
      boxView.isHidden = true
      let r = boxView.frame
      guard r.width >= 8, r.height >= 8, let page = pdfView.page(for: s, nearest: true) else { return }   // a slip
      boxMode = false
      ask(page, r, text: page.selection(for: pdfView.convert(r, to: page))?.string ?? "")
    default:
      boxView.isHidden = true
    }
  }

  /// `r` is in the PDF view's points; the question keeps it as fractions of the page as shown.
  func ask(_ page: PDFPage, _ r: CGRect, text: String) {
    guard let doc = pdfView.document else { return }
    let pr = pdfView.convert(page.bounds(for: .cropBox), from: page)
    let c = r.intersection(pr)
    guard !c.isNull else { return }
    let rect = MarkRect(x: (c.minX - pr.minX) / pr.width, y: (c.minY - pr.minY) / pr.height,
                        w: c.width / pr.width, h: c.height / pr.height)
    preview(Question(page: doc.index(for: page), rect: rect, text: text.trimmingCharacters(in: .whitespacesAndNewlines)), page)
  }

  /// The relay (a Messages API endpoint on the Claude subscription), from `MARGIN_RELAY` in Local.xcconfig.
  static let relay = (Bundle.main.object(forInfoDictionaryKey: "MarginRelay") as? String).flatMap { URL(string: $0) }
    .flatMap { $0.host == nil ? nil : $0 }

  /// Calls `onClose` when it goes away, however it was dismissed.
  final class Sheet: UIViewController {
    var onClose = {}
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); onClose() }
  }

  /// Stands in for the chat panel (Task 7): the marked area, a question, and the answer as plain text, asked through
  /// the relay. A question asked before shows its first question and answer.
  func preview(_ q: Question, _ page: PDFPage) {
    let vc = Sheet()
    marks.openID = q.id
    vc.onClose = { [weak self] in if self?.marks.openID == q.id { self?.marks.openID = nil } }
    vc.view.backgroundColor = .systemBackground
    let image = UIImageView(image: UIImage(data: crop(page, q.rect)))
    image.contentMode = .scaleAspectFit
    image.heightAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
    let label = UILabel()
    label.numberOfLines = 3
    label.accessibilityIdentifier = "question"
    #if !DEBUG
    label.isHidden = true   // where the mark is, for the UI tests
    #endif
    label.text = String(format: "Page %d · x %.3f y %.3f w %.3f h %.3f\n%@",
                        q.page + 1, q.rect.x, q.rect.y, q.rect.w, q.rect.h, String(q.text.prefix(300)))
    let field = UITextField()
    field.placeholder = defaultQuestion
    field.borderStyle = .roundedRect
    field.returnKeyType = .send
    let answer = UITextView()
    answer.isEditable = false
    answer.font = .preferredFont(forTextStyle: .body)
    answer.accessibilityIdentifier = "answer"
    let go = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Ask Claude") { [weak self] a in
      field.resignFirstResponder()
      field.isEnabled = false   // one question per sheet: follow-ups come with the chat panel
      (a.sender as? UIButton)?.isEnabled = false
      self?.answer(q, page, field.text ?? "", into: answer)
    })
    field.addAction(UIAction { _ in go.sendActions(for: .primaryActionTriggered) }, for: .editingDidEndOnExit)
    if let user = q.turns.first(where: { $0.role == "user" }) {   // asked before
      field.text = user.content
      field.isEnabled = false
      go.isEnabled = false
      let reply = q.turns.first { $0.parent == user.id }
      answer.text = (reply?.content ?? "") + (reply?.incomplete == true ? "\n\n(The answer stopped before the end.)" : "")
    }
    let row = UIStackView(arrangedSubviews: [field, go])
    row.spacing = 8
    let stack = UIStackView(arrangedSubviews: [image, label, row, answer])
    stack.axis = .vertical
    stack.spacing = 12
    stack.frame = vc.view.bounds.insetBy(dx: 20, dy: 20)
    stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    vc.view.addSubview(stack)
    vc.modalPresentationStyle = .formSheet
    present(vc, animated: true)
  }

  /// Questions and their chats, one file each, in the app's own folder. The shared iCloud folder comes with Settings.
  let store = ChatStore(local: chatsFolder, shared: nil)
  static var chatsFolder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chats")
  }

  /// Saves the question with its user turn at once, then the answer as it comes (about once a second, marked
  /// incomplete), then the finished answer. A crash, a kill or an error leaves the partial answer marked incomplete.
  func answer(_ q: Question, _ page: PDFPage, _ text: String, into view: UITextView) {
    guard let relay = Self.relay else { view.text = "No relay set (MARGIN_RELAY in Local.xcconfig)."; return }
    guard let url = pdfView.document?.documentURL, let pdf = current?.id else { return }
    var q = q
    let user = Turn(id: Question.newID(), role: "user", content: text.isEmpty ? defaultQuestion : text)
    q.turns.append(user)
    var reply = Turn(id: Question.newID(), role: "assistant", content: "", parent: user.id, model: claudeModel, incomplete: true)
    let store = self.store
    func save(_ reply: Turn?) {
      var s = q
      if let reply { s.turns.append(reply) }
      s.updatedAt = Date()
      do { try store.save(s, pdf) } catch { view.text = (view.text ?? "") + "\n\n(Not saved: \(error.localizedDescription))" }
    }
    save(nil)
    if current?.id == pdf { marks.questions = store.load(pdf) }   // its mark shows at once
    let png = crop(page, q.rect), title = self.title ?? ""
    view.text = "…"
    Task { [q] in
      let paper = await Task.detached { PDFDocument(url: url).map { Paper(title: title, document: $0) } }.value
      guard let paper else { view.text = "Could not read the paper's text."; return save(reply) }
      var lastSave = Date.distantPast
      do {
        for try await piece in MarginCore.ask(body: messagesBody(paper: paper, question: q, png: png, askedTurn: user.id),
                                              key: "relay", base: relay) {
          reply.content += piece
          view.text = reply.content
          if Date().timeIntervalSince(lastSave) > 1 { save(reply); lastSave = Date() }
        }
        reply.incomplete = nil
        save(reply)
      } catch {
        save(reply)
        view.text = reply.content + "\n\n(\(error))"
      }
    }
  }

  #if DEBUG
  /// For the UI tests (PDFKit hides the marks from accessibility): the marks on screen, read when asked, as
  /// "x y w h" in the view's points, then " open" while its chat is open; one per line.
  final class Probe: UILabel {
    var read = { "" }
    override var accessibilityLabel: String? { get { read() } set {} }
  }

  lazy var marksProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 20, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "marks"
    l.accessibilityIdentifier = "marks"
    l.read = { [weak self] in
      guard let self else { return "" }
      return marks.shown.map { m in
        let r = m.convert(m.bounds, to: self.view)
        return String(format: "%.0f %.0f %.0f %.0f", r.minX, r.minY, r.width, r.height) + (m.open ? " open" : "")
      }.joined(separator: "\n")
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: the place as "page y scale".
  lazy var placeLabel: UILabel = {
    let l = UILabel(frame: CGRect(x: 0, y: 0, width: 200, height: 20))
    l.alpha = 0.02
    l.accessibilityIdentifier = "place"
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: three pages of text, each with a red square in the middle; page 2 is turned by 90 degrees.
  static func demoData(password: String? = nil) -> Data {
    let text = "Page %d. The discount rate rho satisfies rho = 1/beta - 1, where beta is the factor by which "
      + "the household weighs next year's consumption against this year's."
    let format = UIGraphicsPDFRendererFormat()
    if let password {
      format.documentInfo = [kCGPDFContextUserPassword as String: password, kCGPDFContextOwnerPassword as String: password]
    }
    let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792), format: format).pdfData { ctx in
      for n in 1...3 {
        ctx.beginPage()
        (String(format: text, n) as NSString).draw(in: CGRect(x: 72, y: 72, width: 468, height: 300),
                                                   withAttributes: [.font: UIFont.systemFont(ofSize: 22)])
        UIColor.red.setFill()
        UIRectFill(CGRect(x: 256, y: 346, width: 100, height: 100))
      }
    }
    if password != nil { return data }
    let doc = PDFDocument(data: data)!
    doc.page(at: 1)?.rotation = 90
    return doc.dataRepresentation()!
  }
  #endif
}
