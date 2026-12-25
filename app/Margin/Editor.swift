import UIKit
import PDFKit
import PencilKit
import MarginCore

/// Edit mode, on for a document the relay builds (`Recent.document`): the pen's marks and the typed texts on a page are changes to make. Once
/// the person moves on to another page, or taps Send, the page goes to the relay with its marks; Claude changes the
/// source there, and the new PDF takes the old one's place, with the marks it acted on gone. Marks can be written on
/// other pages meanwhile. Pages go one at a time, in the order sent. It outlives the PDF's time on screen: an edit under
/// way when the person goes back to the library is finished and saved.
@MainActor final class Editor {
  /// One request: a page's marks, or an edit to undo.
  struct Round {
    let id = UUID().uuidString.lowercased()
    var page: Int?
    var marks: Set<String> = []   // the ones sent, strokes and texts: what was written or changed since stays
    let request: (String) -> EditRequest
  }
  /// What the bar says about the last round.
  struct Result { let text: String; var page: Int?; let commit: String? }

  let document: String, id: String
  unowned let reader: ReaderController
  let relay: EditRelay
  private(set) var pending = PendingMarks()
  private var rounds: [Round] = []
  private var again: Set<Int> = []   // Send was tapped while these pages' marks were on their way: they go next
  private var texts: [String]?       // the shown build's pages, to find each one again in the next
  private var builds = 0             // how many have been put in place
  private var result: Result?
  private var soon: DispatchWorkItem?, fade: DispatchWorkItem?

  static var auto: Bool {   // send when the page is turned
    get { UserDefaults.standard.object(forKey: "editAuto") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "editAuto") }
  }
  /// The relay runs the newest model of that name. Sonnet unless changed: the wait between a mark and its change is short.
  static var model: String {
    get { UserDefaults.standard.string(forKey: "editModel") ?? "sonnet" }
    set { UserDefaults.standard.set(newValue, forKey: "editModel") }
  }

  init(_ document: String, reader: ReaderController, relay: EditRelay) {
    self.document = document
    self.reader = reader
    self.relay = relay
    id = documentID(document)
  }

  static func file(_ id: String) -> URL { ReaderController.documents.appendingPathComponent("\(id).pdf") }
  var showing: Bool { reader.current?.id == id }

  // MARK: marks

  /// The document was opened (not merely rebuilt): what was marked before, and whether its repository has a newer build.
  func opened() {
    if rounds.isEmpty { pending = PendingMarks(found: (0..<(reader.pdfView.document?.pageCount ?? 0)).filter(marked), middle: reader.middlePage ?? 0) }
    render()
    refresh()
  }

  /// The document as its repository has it now, if that is not what is shown. With no connection the last copy stays.
  func refresh() {
    Task {
      guard rounds.isEmpty, let data = try? await relay.pdf(document), rounds.isEmpty else { return }
      try? await settle(data, nil)
    }
  }

  private func marked(_ page: Int) -> Bool {
    reader.marks.ink[page]?.isEmpty == false || reader.marks.texts.contains { $0.page == page }
  }

  /// A page's ink or texts changed.
  func wrote(_ page: Int) {
    if marked(page) { pending.wrote(on: page, middle: reader.middlePage ?? page) } else { pending.erased(page) }
    render()
  }

  /// The page scrolled, or a stroke ended: a second later, marks on pages the person has left are sent.
  func moved() {
    guard Self.auto || !again.isEmpty else { return }
    soon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.sendDue() }
    soon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
  }

  private func sendDue() {
    guard showing, let middle = reader.middlePage else { return }
    if reader.marks.writing || reader.texts.typing { return moved() }
    let asked = again.filter(pending.pages.contains)
    again = []
    for p in Set(Self.auto ? pending.due(middle: middle) : []).union(asked).sorted() { send(p, asked: asked.contains(p)) }
  }

  /// Back to the library counts as moving on.
  func leave() {
    soon?.cancel()
    guard Self.auto else { return }
    for p in pending.due(middle: -1) { send(p, asked: false) }
  }

  /// The Send button: every page with marks, the one on screen and the held ones too.
  func sendAll() {
    reader.texts.end()
    for p in pending.pages { send(p, asked: true) }
  }

  private func send(_ page: Int, asked: Bool) {
    // a page whose marks are on their way waits, or the same marks would be sent twice
    if rounds.contains(where: { $0.page == page }) { if asked { again.insert(page) }; return }
    reader.marks.flush()
    let drawing = reader.marks.ink[page].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing(), texts = reader.marks.texts.filter { $0.page == page }
    guard showing, !(drawing.strokes.isEmpty && texts.isEmpty), let shown = reader.pdfView.document?.page(at: page),
          let (clean, marked) = Self.pictures(shown, drawing, texts, room: reader.marks.room) else { return }
    #if DEBUG
    Self.sent = "page \(page + 1): \(drawing.strokes.count) strokes, texts: " + texts.map(\.text).joined(separator: " | ")
    try? marked.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("marked.jpg"))
    #endif
    let document = self.document, model = Self.model, text = shown.string ?? ""
    pending.hold(page)
    add(Round(page: page, marks: Set(drawing.strokes.map(Self.key) + texts.map(Self.key))) {
      EditRequest(id: $0, document: document, page: page, text: text, model: model, clean: clean, marked: marked)
    })
  }

  func undo(_ commit: String) {
    let document = self.document
    add(Round(page: nil) { EditRequest(id: $0, document: document, undo: commit) })
  }

  /// A stroke is known by when it was made and how many points it has: PencilKit gives it no name that is saved.
  static func key(_ s: PKStroke) -> String {
    "\(Int((s.path.creationDate.timeIntervalSinceReferenceDate * 1000).rounded())) \(s.path.count)"
  }

  /// A text by what it says and where, not by its page or date, which change when a build moves it.
  static func key(_ t: TextBox) -> String { "\(t.id) \(t.x) \(t.y) \(t.color) \(t.text)" }

  #if DEBUG
  static var sent = ""   // for the UI tests: what the last pictures showed
  #endif

  /// The page as shown (with the room beside it: a note may be written there), and the same with the marks: the ink, and the
  /// typed texts as they look on the page. The relay tells Claude that what only the second picture has is the author's. JPEG, at most
  /// 1800 pixels: a slide with a photo is several MB as a PNG, more than a request may carry.
  static func pictures(_ page: PDFPage, _ drawing: PKDrawing, _ texts: [TextBox], room: CGFloat) -> (Data, Data)? {
    pictures(page, encode: { $0.jpegData(compressionQuality: 0.85) }) { size, k in
      let W = size.width / k, H = size.height / k
      var ink = UIImage()
      UITraitCollection(userInterfaceStyle: .light).performAsCurrent {   // in dark mode PencilKit turns dark ink light
        ink = drawing.image(from: CGRect(x: -W * room / (1 + 2 * room), y: 0, width: W, height: H), scale: k)
      }
      ink.draw(in: CGRect(origin: .zero, size: size))
      let w = size.width / (1 + 2 * room), own = CGRect(x: room * w, y: 0, width: w, height: size.height)   // the page without the room
      for t in texts {
        let rtl = isRightToLeft(t.text), s = TextTool.styled(t.text, t.color, k, rtl: rtl)
        s.draw(with: TextTool.frame(t, s, rtl: rtl, in: own, k, room: room), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
      }
    }
  }

  /// The page as shown, and the same with `marks` drawn on it: they get the picture's size and its pixels per page point.
  static func pictures(_ page: PDFPage, encode: (UIImage) -> Data?, marks: (CGSize, CGFloat) -> Void) -> (Data, Data)? {
    guard let sheet = UIImage(data: crop(page, MarkRect(x: 0, y: 0, w: 1, h: 1))) else { return nil }
    let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
    let W = turned ? box.height : box.width, H = turned ? box.width : box.height
    let k = min(1800 / max(W, H), sheet.size.width / W)
    let size = CGSize(width: (W * k).rounded(), height: (H * k).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    func picture(_ with: Bool) -> Data? {
      encode(UIGraphicsImageRenderer(size: size, format: format).image { _ in
        sheet.draw(in: CGRect(origin: .zero, size: size))
        if with { marks(size, k) }
      })
    }
    guard let clean = picture(false), let marked = picture(true) else { return nil }
    return (clean, marked)
  }

  // MARK: rounds

  private func add(_ r: Round) {
    rounds.append(r)
    render()
    guard rounds.count == 1 else { return }   // one runner; it takes them in order
    Task {
      while let r = rounds.first {
        let after = await run(r)
        rounds.removeFirst()
        tell(after)
      }
      moved()   // marks written on a page while its earlier ones were being acted on
    }
  }

  private func run(_ r: Round) async -> Result {
    do {
      var job = try await insist(15) { try await self.relay.send(r.request(r.id)) }
      while !job.over {
        try await Task.sleep(for: .seconds(1))
        // the edit is running on the relay whatever happens here, so a lost connection (or a night asleep) is waited out
        job = try await insist(300) { try await self.relay.job(r.id) }
      }
      let page = rounds.first?.page   // a newer build may have moved it
      guard job.state == "done" else {
        if let page { pending.hold(page) }
        return Result(text: job.note, page: page, commit: nil)
      }
      let data = try await insist(15) { try await self.relay.pdf(self.document) }
      try await settle(data, rounds.first)
      return Result(text: job.note, page: nil, commit: r.page == nil ? nil : job.commit)
    } catch {
      if let page = rounds.first?.page { pending.hold(page) }
      return Result(text: ReaderController.plain(error), page: rounds.first?.page, commit: nil)
    }
  }

  /// Tries again every 2 seconds while there is no connection.
  private func insist<T>(_ times: Int, _ call: () async throws -> T) async throws -> T {
    var n = 0
    while true {
      do { return try await call() } catch AskError.offline where n < times {
        n += 1
        try await Task.sleep(for: .seconds(2))
      }
    }
  }

  /// Puts a new build in the old one's place: the marks it acted on go, and what belongs to a page (other marks,
  /// highlights, questions, the place) moves along if the page did. It works on the saved files, so it does the same when
  /// the document is not on screen. It waits for a quiet moment: never under a moving Pencil or a scrolling page.
  private func settle(_ data: Data, _ round: Round?) async throws {
    let file = Self.file(id)
    if round?.page == nil, (try? Data(contentsOf: file)) == data { return }
    let had = builds
    let old = try? Data(contentsOf: file), known = texts
    let (before, after) = await Task.detached { (known ?? old.flatMap(Self.pages) ?? [], Self.pages(data)) }.value
    guard let after, !after.isEmpty else { throw AskError.other("The new PDF could not be read.") }
    while showing, reader.busy { try await Task.sleep(for: .milliseconds(300)) }

    // a build fetched on opening is dropped once an edit is on its way: that one brings a newer build
    if round == nil, builds != had || !rounds.isEmpty { return }

    // from here to the end nothing waits, so no stroke can come in between
    builds += 1
    if showing { reader.marks.flush() }
    let map = pageMap(before, after)
    func to(_ p: Int) -> Int { p < map.count ? map[p] : min(p, after.count - 1) }
    try data.write(to: file, options: .atomic)
    let left = reader.movePages(id: id, map: to, gone: { p, key in round?.page == p && round?.marks.contains(key) == true })
    if let p = round?.page, !left.contains(to(p)) { pending.erased(p) }
    pending.move(to)
    again = Set(again.map(to))
    for i in rounds.indices { rounds[i].page = rounds[i].page.map(to) }
    if let p = result?.page { result?.page = to(p) }
    texts = after
    if showing, let doc = PDFDocument(url: file) { reader.replace(doc, page: to) }
    else { reader.recents.update(id) { $0.page = to($0.page) } }
  }

  nonisolated static func pages(_ data: Data) -> [String]? {
    PDFDocument(data: data).map { d in (0..<d.pageCount).map { d.page(at: $0)?.string ?? "" } }
  }

  // MARK: what the person sees

  private func tell(_ r: Result) {
    result = r
    fade?.cancel()
    if r.page == nil {   // done: it goes by itself. Not done: it stays, as the marks do
      let w = DispatchWorkItem { [weak self] in self?.result = nil; self?.render() }
      fade = w
      DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: w)
    }
    render()
  }

  func render() {
    guard showing, reader.editor === self else { return }
    reader.sendItem.isEnabled = !pending.pages.isEmpty
    let bar = reader.editBar
    if let r = result {
      var button: (String, () -> Void)?
      if let c = r.commit {
        button = ("Undo", { [weak self] in self?.result = nil; self?.undo(c) })
      } else if let p = r.page {
        button = ("Send Again", { [weak self] in self?.result = nil; self?.send(p, asked: true); self?.render() })
      }
      bar.show(r.text, busy: !rounds.isEmpty, button: button, tap: { [weak self] in self?.read(r) })
    } else if let r = rounds.first {
      let more = rounds.count > 1 ? " · \(rounds.count - 1) more waiting" : ""
      bar.show((r.page.map { "Editing page \($0 + 1)…" } ?? "Undoing an edit…") + more, busy: true, button: nil, tap: {})
    } else { bar.isHidden = true }
  }

  /// The whole note (the bar shows two lines), and the way to clear it.
  private func read(_ r: Result) {
    guard reader.presentedViewController == nil else { return }
    let a = UIAlertController(title: nil, message: r.text, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.result = nil; self?.render() })
    reader.present(a, animated: true)
  }

  /// On a long press of Send.
  func menu() -> [UIMenuElement] {
    let auto = UIAction(title: "Send When I Turn the Page", state: Self.auto ? .on : .off) { [weak self] _ in Self.auto.toggle(); self?.moved() }
    let models = [("sonnet", "Sonnet", "Faster"), ("opus", "Opus", "More careful")].map { m, name, why in
      UIAction(title: name, subtitle: why, state: Self.model == m ? .on : .off) { _ in Self.model = m }
    }
    let past = UIDeferredMenuElement.uncached { [weak self] done in
      Task { @MainActor in
        guard let self, let edits = try? await self.relay.past(self.document) else {
          return done([UIAction(title: "The relay did not answer", attributes: .disabled) { _ in }])
        }
        done(edits.isEmpty ? [UIAction(title: "No edits yet", attributes: .disabled) { _ in }] : edits.map { e in
          UIAction(title: e.note, subtitle: "Page \(e.page) · \(e.date.formatted(date: .abbreviated, time: .shortened))") { [weak self] _ in
            self?.undo(e.commit)
          }
        })
      }
    }
    return [auto, UIMenu(title: "Model", options: .displayInline, children: models),
            UIMenu(title: "Undo an Edit", image: UIImage(systemName: "arrow.uturn.backward"), children: [past]),
            UIAction(title: "Get the Newest Version", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.refresh() }]
  }
}

/// The line over the page that says what an edit is doing or did.
final class EditBar: UIVisualEffectView {
  private let label = UILabel(), spin = UIActivityIndicatorView(style: .medium)
  private let button = UIButton(configuration: .borderless())
  private var press = {}, tap = {}

  init() {
    super.init(effect: UIBlurEffect(style: .systemThickMaterial))
    isHidden = true
    layer.cornerRadius = 14
    clipsToBounds = true
    label.font = .preferredFont(forTextStyle: .subheadline)
    label.numberOfLines = 2
    label.accessibilityIdentifier = "edit"
    button.setContentCompressionResistancePriority(.required, for: .horizontal)
    button.addAction(UIAction { [weak self] _ in self?.press() }, for: .touchUpInside)
    addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    let row = UIStackView(arrangedSubviews: [spin, label, button])
    row.spacing = 10
    row.alignment = .center
    row.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
      row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
      row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
      row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
      row.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  @objc private func tapped() { tap() }

  func show(_ text: String, busy: Bool, button b: (String, () -> Void)?, tap: @escaping () -> Void) {
    label.text = text
    if busy { spin.startAnimating() } else { spin.stopAnimating() }   // it hides when it stops
    button.isHidden = b == nil
    button.configuration?.title = b?.0
    press = b?.1 ?? {}
    self.tap = tap
    isHidden = false
  }
}
