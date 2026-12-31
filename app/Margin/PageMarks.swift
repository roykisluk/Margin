import UIKit
import PDFKit
import PencilKit
import MarginCore

/// Every question's box on its page, as in the web reader's `.mark`: a 2-point outline with a faint fill and its
/// number on a tab above the top left corner; darker while its chat is open. Highlights lie under the marks, one shade
/// per line of text. Neither has a recognizer of its own (a box still takes touches outside Pen and Eraser, see
/// `Mark`): the reader's one tap recognizer finds what is under a tap
/// (`hit(at:in:)`), so a finger, the Pencil and the pointer open a box in every tool, and the Pencil still writes over
/// a box in Pen (where a finger opens it).
final class PageMarks: NSObject, PDFPageOverlayViewProvider {
  var questions: [Question] = [] { didSet { refresh() } }
  var highlights: [Highlight] = [] { didSet { refresh() } }
  var onHighlightTap: (Highlight, UIView) -> Void = { _, _ in }
  var texts: [TextBox] = [] { didSet { refresh() } }
  /// The text being typed: its field shows it, not the page.
  var typed: String? { didSet { refresh() } }

  /// Each page's handwriting (a `PKDrawing`'s bytes; empty: none), in page points as shown. Setting it redraws every
  /// canvas; a stroke drawn here updates it quietly and reaches `onInk` 1 s after the last change, or at `flush()`.
  var ink: [Int: Data] = [:] { didSet { if !quiet { overlays.allObjects.forEach { $0.loadInk() } } } }
  var onInk: (Int, Data) -> Void = { _, _ in }
  /// The reader's list of steps: one Undo covers ink and highlights.
  weak var undo: UndoManager?
  /// The Pen's or the Eraser's tool; nil: the canvases take no touches (Ask, Highlight).
  var pen: PKTool? { didSet { overlays.allObjects.forEach { $0.setPen() } } }
  private var quiet = false
  private var pending: [Int: Data] = [:]
  private var saveSoon: DispatchWorkItem?

  /// Every change to a page's ink made by hand, at once (`onInk` waits a second).
  var onWrite: (Int) -> Void = { _ in }
  /// The Pencil (or the mouse) is on a canvas now, and when it last was: a rebuilt document is not swapped in under it.
  var writing = false
  var lastWrite = Date.distantPast

  func inkChanged(_ page: Int, _ data: Data) {
    quiet = true
    ink[page] = data
    quiet = false
    onWrite(page)
    pending[page] = data
    saveSoon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.flush() }
    saveSoon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
  }

  /// A stroke the app makes (`ReaderController.drawShape`) on a page: ink like the pen's.
  func add(_ s: PKStroke, page: Int) {
    var d = ink[page].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
    d.strokes.append(s)
    lastWrite = Date()
    put(d.dataRepresentation(), on: page)
  }

  /// A page's ink replaced, as one step in Undo (which comes back here, and so gives Redo).
  private func put(_ data: Data, on page: Int) {
    step(page, from: ink[page] ?? Data())
    inkChanged(page, data)
    overlays.allObjects.filter { $0.index == page }.forEach { $0.loadInk() }
  }

  /// Undo gives a page the ink it had. The steps are kept here and not by PencilKit, which drops its own when a drawing is
  /// replaced: a stroke written before a shape could not be undone any more.
  func step(_ page: Int, from before: Data) {
    undo?.registerUndo(withTarget: self) { $0.put(before, on: page) }
    undo?.setActionName("Writing")
  }

  /// Saves what is waiting now: before another PDF is shown, on leaving the reader and going to the background.
  func flush() {
    saveSoon?.cancel()
    let p = pending
    pending = [:]
    for (page, data) in p { onInk(page, data) }
  }
  var openID: String? { didSet { if draft?.id != openID { draft = nil }; refresh() } }
  /// The question being typed about a box just drawn: its box shows from the start, not once it is asked (and saved). It goes when
  /// another question opens or the chat closes.
  var draft: Question?
  var onOpen: (String, PDFPage) -> Void = { _, _ in }
  private let overlays = NSHashTable<Overlay>.weakObjects()

  func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
    let o = Overlay()
    o.marks = self
    o.page = page
    overlays.add(o)
    o.reload()
    return o
  }

  /// The PDF view's scale: the overlays are in page points, so outline and tab are drawn at 1 / scale to stay 2 and
  /// 20 points on screen at any zoom, and the ink's canvas is drawn at the scale (`Overlay.layoutSubviews`).
  var scale: CGFloat = 1 { didSet { overlays.allObjects.forEach { $0.setNeedsLayout() } } }

  /// Room to write beside the pages: the reader widens every page (in memory only) by this share of its width on each
  /// side, as shown. Questions and highlights stay in fractions of the page itself, and ink in its points; only the
  /// view moves them over by the room on the left. Ink may lie in the room (x below 0 or past the page's width).
  var room: CGFloat = 0 { didSet { overlays.allObjects.forEach { $0.loadInk(); $0.setNeedsLayout() } } }

  /// A live deck's marks (`LiveMarks`), over everything else on their pages.
  var live: [LiveShown] = [] { didSet { overlays.allObjects.forEach { $0.reload() } } }
  /// The parts of a live deck's pages that the last build changed, lit for a moment.
  var lit: [(page: Int, rect: MarkRect)] = [] { didSet { overlays.allObjects.forEach { $0.reload() } } }
  var onLiveTap: (String) -> Void = { _ in }

  var onChange = {}

  func refresh() {
    overlays.allObjects.forEach { $0.reload() }
    onChange()
  }

  /// A question's number: its place among all of the document's questions in reading order (by page, then down the
  /// page, then across), so the list in the column reads 1, 2, 3… from the top. A question not saved yet gets the
  /// number it will have.
  func number(_ q: Question) -> Int {
    (questions.filter { $0.id != q.id } + [q]).sorted(by: Self.reading).firstIndex { $0.id == q.id }! + 1
  }

  static func reading(_ a: Question, _ b: Question) -> Bool {
    (a.page, a.rect.y, a.rect.x, a.createdAt) < (b.page, b.rect.y, b.rect.x, b.createdAt)
  }

  /// What a tap at `p` (in `view`'s points) is on: the topmost question's box, its number's tab included and with a few
  /// points of slack, else a highlight's line.
  func hit(at p: CGPoint, in view: UIView) -> UIView? {
    if let b = shownBubbles.last(where: { $0.convert($0.bounds, to: view).insetBy(dx: -4, dy: -4).contains(p) }) { return b }
    if let t = text(at: p, in: view) { return t }
    let box = shown.last { m in
      m.convert(m.bounds.union(m.number.frame), to: view).insetBy(dx: -4, dy: -4).contains(p)
    }
    return box ?? shownShades.last { $0.convert($0.bounds, to: view).contains(p) }
  }

  /// The typed text at `p` (in `view`'s points), with a few points of slack.
  func text(at p: CGPoint, in view: UIView) -> PageText? {
    shownTexts.last { $0.convert($0.bounds, to: view).insetBy(dx: -4, dy: -4).contains(p) }
  }

  /// Slide mode takes a page off the screen, and its overlay may outlive that.
  private var onScreen: [Overlay] { overlays.allObjects.filter { $0.window != nil } }
  /// The marks on screen now (pages PDFKit has not laid out have none).
  var shown: [Mark] { onScreen.flatMap { $0.canvas.subviews.compactMap { $0 as? Mark } } }
  var shownShades: [Shade] { onScreen.flatMap { $0.canvas.subviews.compactMap { $0 as? Shade } } }
  var shownTexts: [PageText] { onScreen.flatMap { $0.canvas.subviews.compactMap { $0 as? PageText } } }
  var shownBubbles: [LiveBubble] { onScreen.flatMap { $0.canvas.subviews.compactMap { $0 as? LiveBubble } } }
  var shownInk: [(page: Int, canvas: PKCanvasView)] {
    onScreen.compactMap { o in o.index.map { ($0, o.ink) } }.sorted { $0.page < $1.page }
  }

  final class Overlay: UIView, PKCanvasViewDelegate {
    weak var marks: PageMarks?
    weak var page: PDFPage?
    /// The page as shown: PDFKit turns the overlay with a turned page, and the canvas turns it back, so marks are laid
    /// out in fractions of the page as shown and their numbers stay upright. In it: highlights, then ink, then marks.
    let canvas = UIView()
    let ink = PKCanvasView()
    private var loading = false
    /// The room on the left in the canvas's points, as last put into the drawing shown (saved ink has none).
    private var shift: CGFloat = 0
    /// The page as shown is this wide in page points, the room included.
    var shownWidth: CGFloat {
      guard let page else { return 0 }
      let b = page.bounds(for: .cropBox)
      return page.rotation % 180 == 0 ? b.width : b.height
    }
    /// The room on the left, in page points: the widened width holds the page and the room on both sides.
    var side: CGFloat { let r = marks?.room ?? 0; return shownWidth * r / (1 + 2 * r) }
    var index: Int? { page.flatMap { $0.document?.index(for: $0) } }
    /// What undo finds while the ink has the keys, as after every stroke of the Pencil: PencilKit's own steps go
    /// nowhere (see `step`), and an undo or a redo, such as the system's with three fingers, is the reader's.
    private final class Steps: UndoManager {
      weak var marks: PageMarks?
      override var canUndo: Bool { marks?.undo?.canUndo ?? false }
      override var canRedo: Bool { marks?.undo?.canRedo ?? false }
      override func undo() { marks?.undo?.undo() }
      override func redo() { marks?.undo?.redo() }
    }
    private let steps: Steps = { let u = Steps(); u.disableUndoRegistration(); return u }()
    override var undoManager: UndoManager? { steps.marks = marks; return steps }
    /// The page's ink when the pen or the eraser last came down, until its first change is a step in Undo.
    private var before: Data?

    func reload() {
      if canvas.superview == nil {
        addSubview(canvas)
        ink.isScrollEnabled = false
        ink.backgroundColor = .clear
        ink.isOpaque = false
        ink.overrideUserInterfaceStyle = .light   // the page is white in dark mode too: ink keeps its colour
        ink.drawingPolicy = ReaderController.mac || ReaderController.fingerPencil ? .anyInput : .pencilOnly
        ink.delegate = self
        canvas.addSubview(ink)
        loadInk()
        setPen()
      }
      canvas.subviews.filter { $0 !== ink }.forEach { $0.removeFromSuperview() }
      guard let marks, let page, let i = page.document?.index(for: page) else { return }
      for h in marks.highlights where h.page == i {
        for r in h.rects {
          let v = Shade(h, r)
          v.onTap = { [weak marks, weak v] in if let v { marks?.onHighlightTap(h, v) } }
          canvas.insertSubview(v, belowSubview: ink)
        }
      }
      for t in marks.texts where t.page == i && t.id != marks.typed { canvas.insertSubview(PageText(t), belowSubview: ink) }
      let questions = marks.questions + [marks.draft].compactMap { $0 }.filter { d in !marks.questions.contains { $0.id == d.id } }
      let numbers = Dictionary(questions.sorted(by: PageMarks.reading).enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { a, _ in a })
      for q in questions where q.page == i && q.rect != .page {   // a call's is about the whole page: no box
        let m = Mark(q.rect, numbers[q.id] ?? 0, open: q.id == marks.openID)
        m.onTap = { [weak marks, weak page] in if let page { marks?.onOpen(q.id, page) } }
        m.isUserInteractionEnabled = marks.pen == nil   // in Pen and Eraser the Pencil writes over a question's box too
        canvas.addSubview(m)
      }
      for l in marks.lit where l.page == i {
        let v = Glow(l.rect)
        canvas.insertSubview(v, belowSubview: ink)
      }
      for s in marks.live where s.mark.page == i {
        if s.showsShape { canvas.addSubview(LiveShapeView(s)) }
        if s.state == "draft" { continue }
        let b = LiveBubble(s)
        b.onTap = { [weak marks] in marks?.onLiveTap(s.mark.id) }
        canvas.addSubview(b)
      }
      setNeedsLayout()
    }

    func loadInk() {
      loading = true
      shift = side
      let d = index.flatMap { marks?.ink[$0] }.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
      ink.drawing = shift == 0 ? d : d.transformed(using: CGAffineTransform(translationX: shift, y: 0))
      loading = false
    }

    func setPen() {
      ink.isUserInteractionEnabled = marks?.pen != nil
      for case let m as Mark in canvas.subviews { m.isUserInteractionEnabled = marks?.pen == nil }
      if let t = marks?.pen { ink.tool = t }
    }

    func canvasViewDidBeginUsingTool(_ c: PKCanvasView) {
      marks?.writing = true
      before = index.map { marks?.ink[$0] ?? Data() }
    }
    func canvasViewDidEndUsingTool(_ c: PKCanvasView) {
      marks?.writing = false
      marks?.lastWrite = Date()
      guard ReaderController.fingerPencil else { return }
      // The Pencil leaves the keys with PencilKit's inner view, a finger does not: do as the Pencil does.
      func inner(_ v: UIView) -> [UIView] { v.subviews.flatMap { [$0] + inner($0) } }
      inner(ink).first { "\(type(of: $0))" == "PKTiledView" }?.becomeFirstResponder()
    }

    func canvasViewDrawingDidChange(_ c: PKCanvasView) {
      guard !loading, let i = index else { return }
      let d = shift == 0 ? c.drawing : c.drawing.transformed(using: CGAffineTransform(translationX: -shift, y: 0))
      if let b = before { marks?.step(i, from: b); before = nil }
      marks?.inkChanged(i, d.strokes.isEmpty ? Data() : d.dataRepresentation())
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let k = 1 / (marks?.scale ?? 1)
      let turn = page?.rotation ?? 0
      canvas.transform = .identity
      canvas.bounds.size = turn % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
      canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
      canvas.transform = CGAffineTransform(rotationAngle: -CGFloat(turn) * .pi / 180)
      let size = canvas.bounds.size, side = self.side, w = size.width - 2 * side   // the page itself, without the room
      func frame(_ r: MarkRect) -> CGRect { CGRect(x: side + r.x * w, y: r.y * size.height, width: r.w * w, height: r.h * size.height) }
      for case let v as Shade in canvas.subviews { v.frame = frame(v.rect) }
      for case let v as PageText in canvas.subviews where v.transform.isIdentity {   // else it is being moved
        v.contentScaleFactor = traitCollection.displayScale * min(4, max(1, marks?.scale ?? 1))   // sharp when the page is zoomed
        v.frame = TextTool.frame(v.box, v.attributedText!, rtl: v.rtl, in: CGRect(x: side, y: 0, width: w, height: size.height), 1,
                                 room: marks?.room ?? 0)
      }
      for case let v as Glow in canvas.subviews { v.frame = frame(v.rect); v.layer.cornerRadius = 4 * k }
      // Sharp ink: drawn at page points and then magnified with the page, it was blurred at any scale above 1. So
      // the canvas is as big as the page is on screen, shrunk back by the same factor, and zoomed in by it, which
      // keeps its drawing in page points (as PencilKit's own zooming does). Capped at 2, which covers fit width on
      // an iPad: each laid-out page has its own canvas, and one the size of a page zoomed further costs a great deal of
      // memory (past 2 the ink softens a little again).
      let z = min(2, max(1, marks?.scale ?? 1))
      ink.transform = .identity
      ink.bounds = CGRect(origin: .zero, size: CGSize(width: size.width * z, height: size.height * z))
      ink.center = CGPoint(x: size.width / 2, y: size.height / 2)
      ink.transform = CGAffineTransform(scaleX: 1 / z, y: 1 / z)
      if ink.zoomScale != z || ink.minimumZoomScale != z {
        ink.minimumZoomScale = z   // the same both ways: no pinch on the canvas itself, so the page's pinch still zooms
        ink.maximumZoomScale = z
        ink.zoomScale = z
      }
      ink.contentSize = ink.bounds.size
      ink.contentOffset = .zero
      for case let m as Mark in canvas.subviews {
        m.frame = frame(m.rect)
        m.layer.borderWidth = 2 * k
        m.layer.cornerRadius = 3 * k
        m.number.transform = CGAffineTransform(scaleX: k, y: k)
        m.number.center = CGPoint(x: (m.number.bounds.width / 2 - 2) * k, y: -12 * k)
      }
      func at(_ p: LivePoint) -> CGPoint { CGPoint(x: side + p.x * w, y: p.y * size.height) }
      for case let v as LiveShapeView in canvas.subviews { v.frame = canvas.bounds; v.layOut(at, k) }
      for case let b as LiveBubble in canvas.subviews { b.layOut(at, k, in: size.width) }
    }

    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
      let v = super.hitTest(p, with: e)
      return v === self || v === canvas ? nil : v
    }
  }

  /// A part of the page that a build changed.
  final class Glow: UIView {
    let rect: MarkRect
    init(_ rect: MarkRect) {
      self.rect = rect
      super.init(frame: .zero)
      backgroundColor = .systemYellow.withAlphaComponent(0.35)
      layer.compositingFilter = "multiplyBlendMode"
      isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }
  }

  /// One line of a highlight, multiplied over the text as a highlighter pen would be; or a line through it. The view covers
  /// the text in both, for taps and the Eraser.
  final class Shade: UIView {
    var onTap = {}
    let highlight: Highlight
    let rect: MarkRect

    init(_ h: Highlight, _ rect: MarkRect) {
      highlight = h
      self.rect = rect
      super.init(frame: .zero)
      isUserInteractionEnabled = false
      if h.strike == true {
        line.backgroundColor = ReaderController.uiColor(h.color, ink: true)
        addSubview(line)
      } else {
        backgroundColor = ReaderController.uiColor(h.color).withAlphaComponent(0.4)
        layer.compositingFilter = "multiplyBlendMode"
      }
    }

    private let line = UIView()
    override func layoutSubviews() {
      super.layoutSubviews()
      let r = MarkRect(x: 0, y: 0, w: bounds.width, h: bounds.height).struck
      line.frame = CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
    }

    required init?(coder: NSCoder) { fatalError() }
  }

  /// A plain view with no recognizer of its own (the reader's `pageTap` finds it, see `hit(at:in:)`), not a UIControl:
  /// the scroll view does not take over a touch that begins on a control and rests before it moves. It still takes
  /// touches outside Pen and Eraser, so PDFKit's text selection leaves a finger resting on it alone and a slow drag
  /// that starts on it scrolls (`testTouchesOnMark`).
  final class Mark: UIView {
    var onTap = {}
    static let blue = UIColor(red: 42 / 255, green: 82 / 255, blue: 190 / 255, alpha: 1)   // reader.css --mark
    let rect: MarkRect
    let open: Bool
    let number = UILabel()

    init(_ rect: MarkRect, _ n: Int, open: Bool) {
      self.rect = rect
      self.open = open
      super.init(frame: .zero)
      layer.borderColor = Self.blue.cgColor
      backgroundColor = Self.blue.withAlphaComponent(open ? 0.14 : 0.07)
      number.text = "\(n)"
      number.font = .systemFont(ofSize: 12, weight: .semibold)
      number.textColor = .white
      number.textAlignment = .center
      number.backgroundColor = Self.blue
      number.layer.cornerRadius = 4
      number.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
      number.clipsToBounds = true
      number.bounds.size = CGSize(width: max(20, number.intrinsicContentSize.width + 12), height: 20)
      addSubview(number)
    }

    required init?(coder: NSCoder) { fatalError() }
  }
}
