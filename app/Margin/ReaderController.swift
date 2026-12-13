import UIKit
import UIKit.UIGestureRecognizerSubclass
import PDFKit
import UniformTypeIdentifiers
import MarginCore

/// The PDF, the Open button, and the two ways to mark a question: Ask Claude in the selection's menu, or a box
/// (the Pencil always draws one; a finger draws one after the Box button). Plus the folder check of Task 1.
final class ReaderController: UIViewController, UIDocumentPickerDelegate {
  let pdfView = PDFView()
  let pencilPan = BoxPan()
  let fingerPan = BoxPan()
  let boxView = UIView()
  lazy var boxItem = UIBarButtonItem(title: "Box", primaryAction: UIAction { [weak self] _ in self?.boxMode.toggle() })
  var picking: Picking = .pdf
  enum Picking { case pdf, folder }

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
    pdfView.frame = view.bounds
    pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(pdfView)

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

    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(title: "Open", primaryAction: UIAction { [weak self] _ in self?.pick(.pdf) }),
      boxItem,
      UIBarButtonItem(title: "Folder test", primaryAction: UIAction { [weak self] _ in self?.folderTest() }),
    ]
  }

  func open(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let doc = PDFDocument(url: url) else { return }
    show(doc, title: url.deletingPathExtension().lastPathComponent)
  }

  func show(_ doc: PDFDocument, title: String) {
    pdfView.document = doc
    self.title = title
    // The Pencil draws boxes; it never scrolls.
    scrollPan?.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { $0.rawValue as NSNumber }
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

  /// Stands in for the chat panel (Task 7): shows what would be sent.
  func preview(_ q: Question, _ page: PDFPage) {
    let vc = UIViewController()
    vc.view.backgroundColor = .systemBackground
    let image = UIImageView(image: UIImage(data: crop(page, q.rect)))
    image.contentMode = .scaleAspectFit
    let label = UILabel()
    label.numberOfLines = 0
    label.accessibilityIdentifier = "question"
    label.text = String(format: "Page %d · x %.3f y %.3f w %.3f h %.3f\n%@",
                        q.page + 1, q.rect.x, q.rect.y, q.rect.w, q.rect.h, String(q.text.prefix(300)))
    let stack = UIStackView(arrangedSubviews: [image, label])
    stack.axis = .vertical
    stack.spacing = 12
    stack.frame = vc.view.bounds.insetBy(dx: 20, dy: 20)
    stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    vc.view.addSubview(stack)
    vc.modalPresentationStyle = .formSheet
    present(vc, animated: true)
  }

  // MARK: the picked folder survives restarts and reinstalls (Task 1, check 1)

  static let bookmarkKey = "chatsFolderBookmark"

  /// Task 1 only: this, the button and the launch call go once the result is in. `silent`: at launch, the result goes to Documents/folder-check.log (read with devicectl), not an alert.
  func folderTest(silent: Bool = false) {
    let report: (String) -> Void = silent ? Self.log : self.report
    guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
      return silent ? report("Folder: no bookmark") : pick(.folder)
    }
    var stale = false
    do {
      let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
      guard url.startAccessingSecurityScopedResource() else { return report("Folder: access refused") }
      defer { url.stopAccessingSecurityScopedResource() }
      if stale { UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmarkKey) }
      let name = "margin-check-\(Int(Date().timeIntervalSince1970)).txt"
      try Data("written \(Date())\n".utf8).write(to: url.appendingPathComponent(name))
      let count = (try FileManager.default.contentsOfDirectory(atPath: url.path)).filter { $0.hasPrefix("margin-check-") }.count
      report("Folder: wrote \(name)\(stale ? " (bookmark was stale, renewed)" : ""). \(count) check files there.")
    } catch {
      report("Folder: \(error.localizedDescription)")
    }
  }

  static func log(_ s: String) {
    let url = URL.documentsDirectory.appendingPathComponent("folder-check.log")
    let line = Data("\(Date()) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() }
    else { try? line.write(to: url) }
  }

  func pick(_ what: Picking) {
    picking = what
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: what == .pdf ? [.pdf] : [.folder])
    picker.delegate = self
    present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { return }
    if picking == .pdf { return open(url) }
    guard url.startAccessingSecurityScopedResource() else { return report("Folder: access refused") }
    defer { url.stopAccessingSecurityScopedResource() }
    do {
      UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmarkKey)
      folderTest()
    } catch { report("Folder: \(error.localizedDescription)") }
  }

  func report(_ s: String) {
    let a = UIAlertController(title: nil, message: s, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default))
    present(a, animated: true)
  }

  #if DEBUG
  /// For the UI tests: three pages of text, each with a red square in the middle; page 2 is turned by 90 degrees.
  static func demoDocument() -> PDFDocument {
    let text = "Page %d. The discount rate rho satisfies rho = 1/beta - 1, where beta is the factor by which "
      + "the household weighs next year's consumption against this year's."
    let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { ctx in
      for n in 1...3 {
        ctx.beginPage()
        (String(format: text, n) as NSString).draw(in: CGRect(x: 72, y: 72, width: 468, height: 300),
                                                   withAttributes: [.font: UIFont.systemFont(ofSize: 22)])
        UIColor.red.setFill()
        UIRectFill(CGRect(x: 256, y: 346, width: 100, height: 100))
      }
    }
    let doc = PDFDocument(data: data)!
    doc.page(at: 1)?.rotation = 90
    return doc
  }
  #endif
}
