import UIKit
import PDFKit
import MarginCore

/// Every question's box on its page, as in the web reader's `.mark`: a 2-point outline with a faint fill and its
/// number on a tab above the top left corner; darker while its chat is open. Tapping one calls `onOpen`. Touches
/// anywhere else go through to the page, so selecting and scrolling work under the marks.
final class PageMarks: NSObject, PDFPageOverlayViewProvider {
  var questions: [Question] = [] { didSet { refresh() } }
  var openID: String? { didSet { refresh() } }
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
  /// 20 points on screen at any zoom.
  var scale: CGFloat = 1 { didSet { overlays.allObjects.forEach { $0.setNeedsLayout() } } }

  var onChange = {}

  func refresh() {
    overlays.allObjects.forEach { $0.reload() }
    onChange()
  }

  /// A question's number: its place among its page's questions, oldest first.
  func number(_ q: Question) -> Int { (questions.filter { $0.page == q.page }.firstIndex { $0.id == q.id } ?? 0) + 1 }

  /// The marks on screen now (pages PDFKit has not laid out have none).
  var shown: [Mark] { overlays.allObjects.flatMap { $0.canvas.subviews.compactMap { $0 as? Mark } } }

  final class Overlay: UIView {
    weak var marks: PageMarks?
    weak var page: PDFPage?
    /// The page as shown: PDFKit turns the overlay with a turned page, and the canvas turns it back, so marks are laid
    /// out in fractions of the page as shown and their numbers stay upright.
    let canvas = UIView()

    /// A question's number is its place among its page's questions, oldest first.
    func reload() {
      if canvas.superview == nil { addSubview(canvas) }
      canvas.subviews.forEach { $0.removeFromSuperview() }
      guard let marks, let page, let i = page.document?.index(for: page) else { return }
      for (n, q) in marks.questions.filter({ $0.page == i }).enumerated() {
        let m = Mark(q.rect, n + 1, open: q.id == marks.openID)
        m.onTap = { [weak marks, weak page] in if let page { marks?.onOpen(q.id, page) } }
        canvas.addSubview(m)
      }
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let k = 1 / (marks?.scale ?? 1)
      let turn = page?.rotation ?? 0
      canvas.transform = .identity
      canvas.bounds.size = turn % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
      canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
      canvas.transform = CGAffineTransform(rotationAngle: -CGFloat(turn) * .pi / 180)
      let size = canvas.bounds.size
      for case let m as Mark in canvas.subviews {
        let r = m.rect
        m.frame = CGRect(x: r.x * size.width, y: r.y * size.height, width: r.w * size.width, height: r.h * size.height)
        m.layer.borderWidth = 2 * k
        m.layer.cornerRadius = 3 * k
        m.number.transform = CGAffineTransform(scaleX: k, y: k)
        m.number.center = CGPoint(x: (m.number.bounds.width / 2 - 2) * k, y: -12 * k)
      }
    }

    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
      let v = super.hitTest(p, with: e)
      return v === self || v === canvas ? nil : v
    }
  }

  /// A plain view with a tap, not a UIControl: the scroll view does not take over a touch that begins on a control
  /// and rests before it moves, so a slow drag starting on a mark would not scroll.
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
      addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @objc func tapped() { onTap() }

    required init?(coder: NSCoder) { fatalError() }
  }
}
