import UIKit
import PDFKit
import MarginCore

/// Text typed on a page (T): a click opens a caret there, Esc or a click elsewhere ends it. A click on a text opens it again, a drag
/// in this tool moves it, and one left empty is gone. It is typed in a field over the reader's view, not in the PDF view, whose
/// recognizers would take its touches; done, it is drawn on the page by `PageText`.
@MainActor final class TextTool: NSObject, UITextViewDelegate {
  static let size: CGFloat = 14   // in the page's points
  unowned let reader: ReaderController
  let pan = ReaderController.BoxPan()   // on a text only (`shouldReceive`)
  private(set) var box: TextBox?   // the one being typed
  private var field: Field?
  private var moved: PageText?

  init(_ reader: ReaderController) {
    self.reader = reader
    super.init()
    pan.maximumNumberOfTouches = 1
    pan.wins = true
    pan.isEnabled = false
    pan.addTarget(self, action: #selector(drag))
    NotificationCenter.default.addObserver(self, selector: #selector(keyboard), name: UIResponder.keyboardDidShowNotification, object: nil)
  }

  var typing: Bool { box != nil }
  var input: UITextView? { field }

  static func styled(_ text: String, _ color: String, _ k: CGFloat, rtl: Bool) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
    p.alignment = rtl ? .right : .left
    return NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size * k), .paragraphStyle: p,
                                                         .foregroundColor: ReaderController.uiColor(color, ink: true)])
  }

  /// Where a text lies: it runs on from its place to the page's edge (or the room's), and there breaks into lines. `f`: the page
  /// itself, `k` times its size.
  static func frame(_ t: TextBox, _ text: NSAttributedString, rtl: Bool, in f: CGRect, _ k: CGFloat, room: CGFloat) -> CGRect {
    let x = f.minX + t.x * f.width, left = f.minX - room * f.width, right = f.maxX + room * f.width
    let s = text.boundingRect(with: CGSize(width: max(40 * k, rtl ? x - left : right - x), height: .greatestFiniteMagnitude),
                              options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).size
    let w = s.width.rounded(.up) + 1
    return CGRect(x: rtl ? x - w : x, y: f.minY + t.y * f.height, width: w, height: s.height.rounded(.up))
  }

  // MARK: typing

  /// A click in the Text tool, in the PDF view's points: the text there, else a new one, its first line at the click's height.
  func tap(at p: CGPoint) {
    if let v = reader.marks.text(at: p, in: reader.pdfView) { return open(v.box) }
    guard let doc = reader.pdfView.document, let page = reader.pdfView.page(for: p, nearest: true) else { return }
    let up = UIFont.systemFont(ofSize: Self.size).lineHeight / 2 * reader.pdfView.scaleFactor
    let at = reader.liveMarks.fraction(CGPoint(x: p.x, y: p.y - up), page)
    open(TextBox(page: doc.index(for: page), x: at.x, y: at.y, text: "", color: reader.color))
  }

  func open(_ t: TextBox) {
    end()
    box = t
    reader.marks.typed = t.id
    let f = Field()
    f.delegate = self
    f.text = t.text
    f.onEscape = { [weak self] in if self?.reader.dictation.stop() == false { self?.end() } }
    field = f
    reader.view.insertSubview(f, belowSubview: reader.column)
    place()
    f.becomeFirstResponder()
  }

  /// Keeps what was typed. Also called when another tool is picked, on leaving the PDF and in the background.
  func end() {
    guard let t = box, let f = field else { return }
    reader.dictation.leave(f)
    var new = t
    new.text = f.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let had = f.isFirstResponder
    box = nil
    field = nil
    f.removeFromSuperview()
    reader.marks.typed = nil
    let old = reader.marks.texts.first { $0.id == t.id }
    if new.text.isEmpty { if let old { reader.changeTexts(remove: [old], name: "Delete Text") } }
    else if new.text != old?.text || new.color != old?.color { reader.changeTexts(add: [new], name: "Text") }
    if had { reader.takeKeys() }
  }

  /// The pen's colour, picked while typing.
  func recolor() { if box != nil { box!.color = reader.color; place() } }

  func textViewDidChange(_ v: UITextView) { place() }

  /// Over its spot, as large as it will be on the page. Called on every scroll, zoom and letter.
  func place() {
    guard let t = box, let f = field, let page = reader.pdfView.document?.page(at: t.page) else { return }
    let k = reader.pdfView.scaleFactor
    // still empty: the keyboard says which way it will run
    let rtl = f.text.isEmpty ? ["he", "ar", "fa"].contains(f.textInputMode?.primaryLanguage?.prefix(2) ?? "") : isRightToLeft(f.text)
    let style = Self.styled(f.text.isEmpty ? " " : f.text, t.color, k, rtl: rtl), attributes = style.attributes(at: 0, effectiveRange: nil)
    if f.markedTextRange == nil {   // else an input method is in the middle of a word
      f.textStorage.setAttributes(attributes, range: NSRange(location: 0, length: f.textStorage.length))
      f.typingAttributes = attributes
      f.textAlignment = rtl ? .right : .left
    }
    f.tintColor = ReaderController.uiColor(t.color, ink: true)
    var r = Self.frame(t, style, rtl: rtl, in: reader.pdfView.convert(reader.shownFrame(page), to: reader.view), k, room: reader.marks.room)
    let caret = 8 * k   // room for the caret and the next letter, so that a line does not break early
    r.size.width += caret
    if rtl { r.origin.x -= caret }
    if f.text.hasSuffix("\n") { r.size.height += UIFont.systemFont(ofSize: Self.size * k).lineHeight }
    f.frame = r
  }

  /// The keyboard on the screen covers the text: the page moves up.
  @objc private func keyboard(_ n: Notification) {
    guard let f = field, let end = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect), let view = reader.view,
          let sv = reader.scrollPan?.view as? UIScrollView else { return }
    let hidden = f.frame.maxY + 12 - view.convert(end, from: nil).minY
    if hidden > 0, end.height > 100 { sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: sv.contentOffset.y + hidden), animated: false) }
  }

  // MARK: moving

  @objc private func drag(_ g: ReaderController.BoxPan) {
    let view = reader.pdfView, p = g.location(in: view), by = CGPoint(x: p.x - g.start.x, y: p.y - g.start.y)
    switch g.state {
    case .began:
      end()
      moved = reader.marks.text(at: g.start, in: view)
      fallthrough
    case .changed:
      moved?.transform = CGAffineTransform(translationX: by.x / view.scaleFactor, y: by.y / view.scaleFactor)
    case .ended:
      guard let v = moved, let doc = view.document, let old = doc.page(at: v.box.page) else { return }
      moved = nil
      let f = reader.shownFrame(old), at = CGPoint(x: f.minX + v.box.x * f.width + by.x, y: f.minY + v.box.y * f.height + by.y)
      guard let page = view.page(for: at, nearest: true) else { return v.transform = .identity }
      let to = reader.liveMarks.fraction(at, page)
      var new = v.box
      new.page = doc.index(for: page); new.x = to.x; new.y = to.y
      reader.changeTexts(add: [new], name: "Move Text")
    default:
      moved?.transform = .identity
      moved = nil
    }
  }

  /// Its own Undo while typing: the letters are not steps of the PDF's.
  private final class Field: UITextView {
    var onEscape = {}
    private let steps = UndoManager()
    override var undoManager: UndoManager? { steps }

    init() {
      super.init(frame: .zero, textContainer: nil)
      ReaderController.setHelp(self)
      isScrollEnabled = false
      backgroundColor = .clear
      textContainerInset = .zero
      textContainer.lineFragmentPadding = 0
      accessibilityIdentifier = "textBox"
    }
    required init?(coder: NSCoder) { fatalError() }

    override var keyCommands: [UIKeyCommand]? {
      let esc = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))
      esc.wantsPriorityOverSystemBehavior = true   // or it may mean Back
      return [esc]
    }
    @objc private func escape() { onEscape() }
  }
}

/// A typed text on its page (`PageMarks.Overlay` lays it out). Like a question's box it has no recognizer of its own.
final class PageText: UILabel {
  let box: TextBox
  let rtl: Bool

  init(_ t: TextBox) {
    box = t
    rtl = isRightToLeft(t.text)
    super.init(frame: .zero)
    numberOfLines = 0
    attributedText = TextTool.styled(t.text, t.color, 1, rtl: rtl)
    isUserInteractionEnabled = false
  }
  required init?(coder: NSCoder) { fatalError() }
}
