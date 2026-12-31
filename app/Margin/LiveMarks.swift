import UIKit
import PDFKit
import MarginCore

/// A mark as the page shows it. A finished one is only a dot, until a click on the dot opens it again.
struct LiveShown: Equatable {
  var mark: LiveMark
  var state: String            // draft while its note is written, then as `liveState` (held: not sent yet)
  var open = false
  var fresh = false            // done less than 10 s ago: a tick, not yet a dot
  var showsShape: Bool { state != "done" || open }
}

/// Marking a live deck: a shape drawn with the mouse, a note typed under it (Enter sends it to the session, or keeps it until ⌘ Enter: `Editor.auto`), and a bubble at
/// the mark with what Claude did or answered, where the person can write back. The shapes are drawn here, not by PencilKit,
/// so each is one thing that can be sent, moved with its page and cleared.
@MainActor final class LiveMarks: NSObject {
  unowned let reader: ReaderController
  let pan = ReaderController.BoxPan()
  private(set) var draft: LiveMark?
  private(set) var openID: String?
  private(set) var card: LiveCard?
  private let preview = CAShapeLayer()
  private var points: [CGPoint] = []         // of the drag under way, in the PDF view
  private var noteSoon: DispatchWorkItem?
  private var doneAt: [String: Date] = [:]
  private var unsent: [String: String] = [:]   // replies typed and not sent, by mark: back when its bubble opens again

  init(_ reader: ReaderController) {
    self.reader = reader
    super.init()
    pan.addTarget(self, action: #selector(dragged))
    LiveShapeView.style(preview, width: 2)
    reader.pdfView.layer.addSublayer(preview)
  }

  /// A note is open or on its way, or a reply is being written.
  var typing: Bool { draft != nil || card?.input.isFirstResponder == true }
  var drawing: Bool { pan.state == .began || pan.state == .changed }

  /// Another PDF, or none. A reply not sent yet waits for its bubble.
  func reset() {
    keepReply()
    draft = nil; openID = nil; doneAt = [:]
    noteSoon?.cancel()
    preview.path = nil
    closeCard()
    let now = Date.distantPast
    for m in reader.live?.marks ?? [] where reader.live?.state(m) == "done" { doneAt[m.id] = now }   // done before: dots at once
    refresh()
  }

  func refresh() {
    guard let deck = reader.live else { reader.marks.live = []; return }
    var shown: [LiveShown] = []
    for m in deck.marks where m.cleared != true {
      let s = deck.state(m)
      if s != "done" { doneAt[m.id] = nil } else if doneAt[m.id] == nil {
        doneAt[m.id] = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.1) { [weak self] in self?.refresh() }
      }
      shown.append(LiveShown(mark: m, state: s, open: m.id == openID, fresh: doneAt[m.id].map { Date().timeIntervalSince($0) < 10 } ?? false))
    }
    if let id = openID {
      if let s = shown.first(where: { $0.mark.id == id }) { card?.show(s, deck.replies[id]) } else { closeBubble() }
    }
    if let draft { shown.append(LiveShown(mark: draft, state: "draft")) }
    if reader.marks.live != shown { reader.marks.live = shown }
    reader.sendItem.tintColor = shown.contains { $0.state == "held" } ? nil : .tertiaryLabel
    place()
  }

  // MARK: drawing

  @objc private func dragged(_ g: ReaderController.BoxPan) {
    guard let shape = reader.liveShape else { return }
    let live = reader.live != nil
    let p = g.location(in: reader.pdfView)
    switch g.state {
    case .began:
      noteSoon?.cancel()
      closeBubble()
      // a drawing goes on while nothing is typed for it; any other note left open is sent (or kept) if it says something
      if let d = draft, let card { if card.text.isEmpty, d.shape == .draw, shape == .draw { closeCard() } else if card.text.isEmpty { cancel() } else { send() } }
      reader.becomeFirstResponder()
      reader.pdfView.clearSelection()
      points = [g.start, p]
      preview.strokeColor = (live ? LiveShapeView.color : ReaderController.uiColor(reader.color, ink: true)).cgColor
      preview.lineWidth = live ? 2 : reader.shapeWidth * reader.pdfView.scaleFactor
    case .changed: if shape == .draw { points.append(p) } else { points = [g.start, p] }
    case .ended: finish(shape)
    default: noteLater()
    }
    let drawing = g.state == .began || g.state == .changed
    preview.path = drawing ? LiveShapeView.path(shape, [points], head: live ? 14 : reader.inkHead * reader.pdfView.scaleFactor).cgPath : nil
  }

  private func finish(_ shape: LiveShape) {
    let xs = points.map(\.x), ys = points.map(\.y)
    guard hypot(xs.max()! - xs.min()!, ys.max()! - ys.min()!) >= 8, let doc = reader.pdfView.document,
          let page = draft.flatMap({ doc.page(at: $0.page) }) ?? reader.pdfView.page(for: points[0], nearest: true)
    else { return noteLater() }   // a slip
    guard reader.live != nil else { return reader.drawShape(shape, from: points[0], to: points.last!) }
    let stroke = points.map { fraction($0, page) }
    if draft != nil { draft!.strokes.append(stroke) } else { draft = make(shape, [stroke], page, doc) }
    refresh()
    if shape == .draw { noteLater() } else { openNote() }
  }

  /// `d` takes several strokes: the note opens 1 s after the last one.
  private func noteLater() {
    guard draft != nil, card == nil else { return }
    noteSoon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.openNote() }
    noteSoon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
  }

  /// Ask Claude in the selection's menu: the selection's lines are the shape.
  func ask(_ sel: PDFSelection) {
    guard let doc = reader.pdfView.document, let page = sel.pages.first else { return }
    if card != nil { if draft != nil, card?.text.isEmpty == false { send() } else { cancel(); closeBubble() } }
    let strokes = sel.selectionsByLine().filter { $0.pages.contains(page) }.map { line -> [LivePoint] in
      let r = reader.pdfView.convert(line.bounds(for: page), from: page)
      return [fraction(CGPoint(x: r.minX, y: r.minY), page), fraction(CGPoint(x: r.maxX, y: r.maxY), page)]
    }
    draft = make(.text, strokes, page, doc)
    draft?.under = sel.string ?? ""
    reader.pdfView.clearSelection()
    refresh()
    openNote()
  }

  /// A note without a drag, about a small box at `p`; or the note of the drawing under way.
  func note(at p: CGPoint) {
    if draft == nil {
      guard let doc = reader.pdfView.document, let page = reader.pdfView.page(for: p, nearest: true) else { return }
      draft = make(.box, [[fraction(CGPoint(x: p.x - 20, y: p.y - 20), page), fraction(CGPoint(x: p.x + 20, y: p.y + 20), page)]], page, doc)
    }
    noteSoon?.cancel()
    refresh()
    openNote()
  }

  private func make(_ shape: LiveShape, _ strokes: [[LivePoint]], _ page: PDFPage, _ doc: PDFDocument) -> LiveMark {
    let i = doc.index(for: page), labels = (0..<doc.pageCount).map { doc.page(at: $0)?.label ?? "" }
    return LiveMark(id: Question.newID(), page: i, label: labels[i], click: liveClicks(labels)[i], shape: shape, strokes: strokes,
                    words: "", under: "", pageText: "", messages: [])
  }

  /// A point of the PDF view in fractions of the page as shown, kept on the page (or the room beside it).
  func fraction(_ p: CGPoint, _ page: PDFPage) -> LivePoint {
    let f = reader.shownFrame(page), room = reader.marks.room
    return LivePoint(x: min(1 + room, max(-room, (p.x - f.minX) / f.width)), y: min(1, max(0, (p.y - f.minY) / f.height)))
  }

  private func corners(_ m: LiveMark) -> CGRect {
    let all = m.strokes.flatMap { $0 }, xs = all.map(\.x), ys = all.map(\.y)
    return CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
  }

  /// The text the shape points at: a line's or an arrow's ends, or what lies inside the rest.
  private func under(_ m: LiveMark, _ page: PDFPage) -> String {
    let view = reader.pdfView, f = reader.shownFrame(page)
    if m.shape == .arrow || m.shape == .line, let a = m.strokes.first?.first, let b = m.strokes.first?.last {
      let ends = [a, b].map { p in
        page.selectionForLine(at: view.convert(CGPoint(x: f.minX + p.x * f.width, y: f.minY + p.y * f.height), to: page))?.string ?? ""
      }
      return "where it starts: \(ends[0].isEmpty ? "no text" : ends[0]); where it ends: \(ends[1].isEmpty ? "no text" : ends[1])"
    }
    let c = corners(m)
    let r = CGRect(x: f.minX + c.minX * f.width, y: f.minY + c.minY * f.height, width: c.width * f.width, height: c.height * f.height)
    return page.selection(for: view.convert(r, to: page))?.string ?? ""
  }

  /// The page as shown, and the same with the mark, as PNGs.
  static func pictures(_ page: PDFPage, _ m: LiveMark, room: CGFloat) -> (Data, Data)? {
    Editor.pictures(page, encode: { $0.pngData() }) { size, _ in
      let path = LiveShapeView.path(m.shape, m.strokes.map { $0.map {
        CGPoint(x: ($0.x + room) / (1 + 2 * room) * size.width, y: $0.y * size.height)
      } }, head: size.width / 50)
      path.lineWidth = size.width / 360
      path.lineCapStyle = .round
      LiveShapeView.color.setStroke()
      path.stroke()
    }
  }

  // MARK: the note

  private func openNote() {
    guard draft != nil, card == nil else { return }
    let c = LiveCard(note: true)
    c.input.onEnter = { [weak self] in self?.send() }
    c.input.onSend = { [weak self] in self?.sendAll() }
    c.input.onEscape = { [weak self] in if self?.reader.dictation.stop() == false { self?.cancel() } }
    put(c)
    c.input.becomeFirstResponder()
  }

  /// Enter: the mark is saved for the session, with an empty note too, and the page is free again. Not `now`: it is kept until it is sent.
  func send(now: Bool? = nil) {
    guard var m = draft else { return }
    m.held = card?.text ?? ""
    draft = nil
    closeCard()
    save(m, send: now ?? Editor.auto)
  }

  /// ⌘ Enter, and Send Marks: the note being written and every one kept back.
  func sendAll() {
    send(now: true)
    sendKept()
  }
  func sendKept() {
    for m in reader.live?.marks ?? [] where m.held != nil && m.cleared != true { save(m, send: true) }
  }

  /// The pictures are made anew when a kept mark is sent: the deck may have been built again since.
  private func save(_ mark: LiveMark, send: Bool) {
    guard let deck = reader.live, let page = reader.pdfView.document?.page(at: mark.page) else { return }
    var m = mark
    if send, let text = m.held { m.messages = [LiveMessage(id: Question.newID(), text: text, at: Date())]; m.held = nil }
    m.words = liveWords(m.shape, m.strokes)
    if m.shape != .text { m.under = under(m, page) }
    m.pageText = page.string ?? ""
    let (clean, marked) = Self.pictures(page, m, room: reader.marks.room) ?? (Data(), Data())
    deck.send(m, picture: clean, marked: marked)
    refresh()
  }

  /// Another PDF, or back to the library: a note that says something is sent (or kept), as when another shape is drawn.
  func leave() { if draft != nil, card?.text.isEmpty == false { send() } }

  /// One page at a time, and another one came: a note or a bubble does not stay without its mark.
  func turned(to page: Int) {
    guard card != nil, let m = draft ?? reader.live?.marks.first(where: { $0.id == openID }), m.page != page else { return }
    leave()
    cancel()
    closeBubble()
  }

  /// Esc: no mark.
  func cancel() {
    guard draft != nil else { return }
    noteSoon?.cancel()
    draft = nil
    closeCard()
    refresh()
  }

  // MARK: the bubble

  func tapped(_ id: String) {
    if draft != nil { return }
    if openID == id { closeBubble(); return }
    closeBubble()
    openID = id
    let c = LiveCard(note: false)
    c.input.onSend = { [weak self, weak c] in
      if c?.text.isEmpty == false { c?.input.onEnter() }
      self?.sendAll()
    }
    c.input.onEnter = { [weak self, weak c] in
      guard let self, let c, !c.text.isEmpty else { return }
      say(c.text)
      c.input.text = ""
      c.input.resignFirstResponder()
      reader.becomeFirstResponder()
      refresh()
    }
    c.input.onEscape = { [weak self] in if self?.reader.dictation.stop() == false { self?.closeBubble() } }
    c.onUndo = { [weak self] in self?.say("Undo this change.") }
    c.onAgain = { [weak self] in
      guard let self, let m = reader.live?.marks.first(where: { $0.id == self.openID }) else { return }
      if m.held != nil { save(m, send: true) } else { say("Send again.") }
      closeBubble()
    }
    c.onClear = { [weak self] in
      guard let self, let deck = reader.live, var m = deck.marks.first(where: { $0.id == self.openID }) else { return }
      closeBubble()
      m.cleared = true
      deck.save(m)
    }
    c.input.text = unsent.removeValue(forKey: id) ?? ""
    put(c)
    refresh()
  }

  private func say(_ text: String) {
    guard let deck = reader.live, var m = deck.marks.first(where: { $0.id == openID }) else { return }
    if let h = m.held { m.held = h.isEmpty ? text : h + "\n" + text }   // more for a note not sent yet
    else { m.messages.append(LiveMessage(id: Question.newID(), text: text, at: Date())) }
    deck.save(m)
  }

  private func keepReply() { if let id = openID, let c = card, !c.text.isEmpty { unsent[id] = c.input.text } }

  /// True if one was open.
  @discardableResult func closeBubble() -> Bool {
    guard openID != nil else { return false }
    keepReply()
    openID = nil
    closeCard()
    refresh()
    return true
  }

  // MARK: the card

  private func put(_ c: LiveCard) {
    card = c
    c.onResize = { [weak self] in self?.place() }
    reader.view.insertSubview(c, belowSubview: reader.column)   // not in the PDF view, whose recognizers would take its touches
    place()
  }

  private func closeCard() {
    guard let c = card else { return }
    reader.dictation.leave(c.input)
    card = nil
    let had = c.input.isFirstResponder
    c.removeFromSuperview()
    if had { reader.becomeFirstResponder() }   // the letters pick shapes again
  }

  /// Under its mark, or over it where there is no room, and always in sight. Called on every scroll and zoom.
  func place() {
    guard let c = card, let m = draft ?? reader.live?.marks.first(where: { $0.id == openID }),
          let page = reader.pdfView.document?.page(at: m.page) else { return }
    let f = reader.pdfView.convert(reader.shownFrame(page), to: reader.view), k = corners(m)
    let area = reader.pdfView.frame.inset(by: reader.view.safeAreaInsets).insetBy(dx: 8, dy: 8)
    let size = c.systemLayoutSizeFitting(CGSize(width: min(LiveCard.width, area.width), height: 0), withHorizontalFittingPriority: .required,
                                         verticalFittingPriority: .fittingSizeLevel)
    let bottom = f.minY + k.maxY * f.height + 10, top = f.minY + k.minY * f.height - 10 - size.height
    let y = bottom + size.height <= area.maxY || top < area.minY ? bottom : top
    c.frame = CGRect(origin: CGPoint(x: max(area.minX, min(f.minX + k.minX * f.width, area.maxX - size.width)),
                                     y: max(area.minY, min(y, area.maxY - size.height))), size: size)
  }
}

/// A mark's shape, over the whole page: 2 points wide on screen at any zoom (`PageMarks.Overlay` lays it out).
final class LiveShapeView: UIView {
  static let color = UIColor.systemRed
  override class var layerClass: AnyClass { CAShapeLayer.self }
  let shown: LiveShown

  init(_ s: LiveShown) {
    shown = s
    super.init(frame: .zero)
    isUserInteractionEnabled = false
  }

  required init?(coder: NSCoder) { fatalError() }

  func layOut(_ at: (LivePoint) -> CGPoint, _ k: CGFloat) {
    let l = layer as! CAShapeLayer
    Self.style(l, width: 2 * k)
    l.path = Self.path(shown.mark.shape, shown.mark.strokes.map { $0.map(at) }, head: 14 * k).cgPath
  }

  static func style(_ l: CAShapeLayer, width: CGFloat) {
    l.strokeColor = color.cgColor
    l.fillColor = nil
    l.lineWidth = width
    l.lineCap = .round
    l.lineJoin = .round
  }

  static func path(_ s: LiveShape, _ strokes: [[CGPoint]], head: CGFloat) -> UIBezierPath {
    let path = UIBezierPath()
    for points in strokes {
      guard let a = points.first, let b = points.last else { continue }
      let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
      switch s {
      case .box, .text: path.append(UIBezierPath(rect: r))
      case .circle: path.append(UIBezierPath(ovalIn: r))
      case .draw:
        path.move(to: a)
        points.dropFirst().forEach { path.addLine(to: $0) }
      case .arrow, .line:
        path.move(to: a)
        path.addLine(to: b)
        guard s == .arrow else { continue }
        let angle = atan2(b.y - a.y, b.x - a.x)
        for side in [-0.45, 0.45] {
          path.move(to: b)
          path.addLine(to: CGPoint(x: b.x - head * cos(angle + side), y: b.y - head * sin(angle + side)))
        }
      }
    }
    return path
  }
}

/// At the mark's top right corner: turning while the mark waits or Claude works on it, then a tick that shrinks to a dot, a speech
/// mark for an answer, or a warning. Like `Mark`, it has no recognizer of its own (`PageMarks.hit`).
final class LiveBubble: UIView {
  let shown: LiveShown
  var onTap = {}

  init(_ s: LiveShown) {
    shown = s
    super.init(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
    let dot = s.state == "done" && !s.fresh && !s.open
    let face = UIView(frame: dot ? CGRect(x: 7, y: 7, width: 10, height: 10) : bounds)
    face.layer.cornerRadius = face.bounds.width / 2
    face.backgroundColor = dot ? .systemGreen.withAlphaComponent(0.7) : .white
    addSubview(face)
    if dot { return }
    face.layer.borderColor = UIColor.systemGray3.cgColor
    face.layer.borderWidth = 1
    let icons: [String: (String, UIColor)] = ["done": ("checkmark", .systemGreen), "answer": ("text.bubble.fill", .systemBlue),
                                              "held": ("paperplane", .systemGray), "failed": ("exclamationmark.triangle.fill", .systemOrange)]
    if let (name, color) = icons[s.state] {
      let i = UIImageView(image: UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
      i.tintColor = color
      i.contentMode = .center
      i.frame = bounds
      addSubview(i)
    } else {
      let spin = UIActivityIndicatorView(style: .medium)
      spin.color = s.state == "working" ? .systemBlue : .systemGray
      spin.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
      spin.center = CGPoint(x: bounds.midX, y: bounds.midY)
      spin.startAnimating()
      addSubview(spin)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  func layOut(_ at: (LivePoint) -> CGPoint, _ k: CGFloat, in width: CGFloat) {
    let all = shown.mark.strokes.flatMap { $0 }
    let p = at(LivePoint(x: all.map(\.x).max() ?? 0, y: all.map(\.y).min() ?? 0))
    transform = CGAffineTransform(scaleX: k, y: k)
    center = CGPoint(x: min(p.x + 10 * k, width - 12 * k), y: max(p.y - 10 * k, 12 * k))
  }
}

/// Enter ends the text, ⌘ Enter sends it and all that waits, Shift-Enter is a new line, Esc leaves it.
final class LiveText: UITextView, UITextViewDelegate {
  var onEnter = {}, onSend = {}, onEscape = {}
  private let hint = UILabel()

  init(hint text: String) {
    super.init(frame: .zero, textContainer: nil)
    delegate = self
    ReaderController.setHelp(self)
    isScrollEnabled = false
    font = .preferredFont(forTextStyle: .body)
    backgroundColor = .clear
    textContainerInset = UIEdgeInsets(top: 6, left: 2, bottom: 6, right: 2)
    hint.text = text
    hint.font = font
    hint.textColor = .placeholderText
    hint.frame = CGRect(x: 7, y: 6, width: 260, height: 22)
    addSubview(hint)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var text: String! { didSet { hint.isHidden = !text.isEmpty } }

  /// What each key does, as the cheat sheet says it.
  static let keys: [(input: String, flags: UIKeyModifierFlags, act: Selector, what: String)] = [
    ("\r", [], #selector(enter), "Send the note, or keep it (Tools > Send Changes Automatically)"),
    ("\r", .command, #selector(sendAll), "Send the note and all that were kept"),
    ("\r", .shift, #selector(newLine), "New line"),
    (UIKeyCommand.inputEscape, [], #selector(escape), "Drop the note, close the bubble, or put the shape away"),
  ]

  override var keyCommands: [UIKeyCommand]? {
    guard markedTextRange == nil else { return super.keyCommands }   // Enter picks a word of the input method first
    let all = Self.keys.map { UIKeyCommand(input: $0.input, modifierFlags: $0.flags, action: $0.act) }
    all.forEach { $0.wantsPriorityOverSystemBehavior = true }
    return all
  }

  @objc private func enter() { onEnter() }
  @objc private func sendAll() { onSend() }
  @objc private func escape() { onEscape() }
  @objc private func newLine() { if let r = selectedTextRange { replace(r, withText: "\n"); textViewDidChange(self) } }

  func textView(_ v: UITextView, shouldChangeTextIn r: NSRange, replacementText t: String) -> Bool {
    guard t == "\n" else { return true }   // Return on the screen's keyboard
    onEnter()
    return false
  }

  func textViewDidChange(_ v: UITextView) {
    hint.isHidden = !text.isEmpty
    isScrollEnabled = contentSize.height > 140
    (superview?.superview?.superview as? LiveCard)?.onResize()
  }
}

/// The box under a mark: its note while that is typed, later what was said about it, with a line to write back.
final class LiveCard: UIVisualEffectView {
  static let width: CGFloat = 320
  let input: LiveText
  var onUndo = {}, onAgain = {}, onClear = {}, onResize = {}
  private let thread = UITextView()
  private let buttons = UIStackView()
  private lazy var threadHeight = thread.heightAnchor.constraint(equalToConstant: 0)
  private var shown: (LiveShown, LiveReply?)?
  var text: String { input.text.trimmingCharacters(in: .whitespacesAndNewlines) }

  init(note: Bool) {
    input = LiveText(hint: note ? "What to change, or a question" : "Reply")
    super.init(effect: UIBlurEffect(style: .systemThickMaterial))
    layer.cornerRadius = 10
    layer.borderWidth = 1
    layer.borderColor = UIColor.separator.cgColor
    clipsToBounds = true
    input.accessibilityIdentifier = note ? "liveNote" : "liveReply"
    thread.accessibilityIdentifier = "liveThread"
    thread.isEditable = false
    thread.isScrollEnabled = false
    thread.backgroundColor = .clear
    thread.textContainerInset = UIEdgeInsets(top: 4, left: 2, bottom: 4, right: 2)
    buttons.spacing = 14
    let row = UIStackView(arrangedSubviews: [buttons, UIView()])
    let all = UIStackView(arrangedSubviews: note ? [input] : [thread, input, row])
    all.axis = .vertical
    all.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(all)
    NSLayoutConstraint.activate([
      all.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8), all.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
      all.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6), all.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
      input.heightAnchor.constraint(greaterThanOrEqualToConstant: 34), input.heightAnchor.constraint(lessThanOrEqualToConstant: 150),
      threadHeight,
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(_ s: LiveShown, _ r: LiveReply?) {
    if let (a, b) = shown, a == s, b == r { return }
    shown = (s, r)
    let t = NSMutableAttributedString(), body = UIFont.preferredFont(forTextStyle: .subheadline)
    func add(_ who: String, _ what: String, _ color: UIColor) {
      if t.length > 0 { t.append(NSAttributedString(string: "\n")) }
      t.append(NSAttributedString(string: who + "  ", attributes: [.font: UIFont.boldSystemFont(ofSize: body.pointSize), .foregroundColor: color]))
      t.append(NSAttributedString(string: what, attributes: [.font: body, .foregroundColor: UIColor.label]))
    }
    for m in s.mark.messages {
      add("You", m.text.isEmpty ? "(no note)" : m.text, .secondaryLabel)
      if let a = r?.turns.first(where: { $0.to == m.id }) { add("Claude", a.text, .systemBlue) }
    }
    if let h = s.mark.held { add("Not sent", h.isEmpty ? "(no note)" : h, .secondaryLabel) }
    thread.attributedText = t
    // set here: on the Mac the text view's own height, taken before it had its width, cut off the last line
    let tall = thread.sizeThatFits(CGSize(width: Self.width - 16, height: .greatestFiniteMagnitude)).height.rounded(.up)
    threadHeight.constant = min(tall, 260)
    thread.isScrollEnabled = tall > 260
    buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
    func button(_ title: String, _ act: @escaping () -> Void) {
      var c = UIButton.Configuration.plain()
      c.title = title
      c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
      buttons.addArrangedSubview(UIButton(configuration: c, primaryAction: UIAction { _ in act() }))
    }
    if s.state == "done" { button("Undo Change") { [weak self] in self?.onUndo() } }
    if s.state != "done", s.state != "answer" { button(s.state == "held" ? "Send" : "Send Again") { [weak self] in self?.onAgain() } }
    button("Clear") { [weak self] in self?.onClear() }
    onResize()
  }
}

extension UIResponder {
  private static weak var found: UIResponder?
  /// The one that gets the keys now.
  static var first: UIResponder? {
    found = nil
    UIApplication.shared.sendAction(#selector(noteFirst), to: nil, from: nil, for: nil)
    return found
  }
  @objc private func noteFirst() { UIResponder.found = self }
}
