import UIKit
import PDFKit

/// A reading guide, like a finger or a pen under the line being read. Its look is a ruler (a band on the line) or a
/// window (everything but the line dimmed); it moves by dragging the band, or follows where the Pencil (on the Mac, the
/// mouse) hovers. Either way it snaps to the PDF's text lines and stays on its line while the page scrolls and zooms.
final class LineGuide: UIView {
  enum Look: String { case off, ruler, window }
  enum Follow: String { case drag, hover }
  static let lookKey = "lineGuide", followKey = "lineGuideFollow"

  var look = Look(rawValue: UserDefaults.standard.string(forKey: lookKey) ?? "") ?? .off {
    didSet { UserDefaults.standard.set(look.rawValue, forKey: Self.lookKey); changed() }
  }
  var follow = Follow(rawValue: UserDefaults.standard.string(forKey: followKey) ?? "") ?? .drag {
    didSet { UserDefaults.standard.set(follow.rawValue, forKey: Self.followKey); changed() }
  }

  weak var pdfView: PDFView?
  /// The line it is on: its page and its rect in that page's points. Nil until first placed in a document.
  var line: (page: PDFPage, rect: CGRect)?
  private(set) var band = CGRect.zero
  private let shade = CAShapeLayer()
  private let rule = CALayer()
  lazy var drag = Drag(target: self, action: #selector(dragged))
  lazy var hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))

  init(_ pdfView: PDFView) {
    self.pdfView = pdfView
    super.init(frame: pdfView.bounds)
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.fillRule = .evenOdd
    rule.backgroundColor = UIColor.systemOrange.cgColor
    layer.addSublayer(shade)
    layer.addSublayer(rule)
    addGestureRecognizer(drag)
    pdfView.addGestureRecognizer(hover)
    #if DEBUG
    isAccessibilityElement = true   // for the UI tests: its label is the band, "x y w h"
    accessibilityIdentifier = "lineGuide"
    #endif
    changed()
  }
  required init?(coder: NSCoder) { fatalError() }

  func changed() {
    isHidden = look == .off
    hover.isEnabled = look != .off && follow == .hover
    update()
  }

  /// Only the band takes touches (a little taller, for a finger); the rest of the page is the page's.
  override func point(inside p: CGPoint, with event: UIEvent?) -> Bool {
    !isHidden && band.insetBy(dx: 0, dy: -12).contains(p)
  }

  /// Moves to the text line at `p` (in the PDF view's points); where there is no text, a line-high band at `p`.
  func place(at p: CGPoint) {
    guard let v = pdfView, let page = v.page(for: p, nearest: true) else { return }
    let pp = v.convert(p, to: page)
    var r = page.selectionForLine(at: pp)?.bounds(for: page) ?? .zero
    if r.isEmpty || r.height > 40 { r = CGRect(x: pp.x, y: pp.y - 6, width: 1, height: 12) }
    line = (page, r)
    update()
  }

  /// Redraws at the line's place on screen; called on every scroll and zoom.
  func update() {
    guard !isHidden, let v = pdfView, v.document != nil else { return }
    if line == nil || line!.page.document !== v.document { place(at: CGPoint(x: v.bounds.midX, y: v.bounds.height / 3)); return }
    let (page, r) = line!
    let pageFrame = v.convert(page.bounds(for: v.displayBox), from: page)
    let lr = v.convert(r, from: page)
    band = CGRect(x: pageFrame.minX, y: lr.minY - 3, width: pageFrame.width, height: lr.height + 6)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let path = UIBezierPath(rect: band)
    if look == .window { path.append(UIBezierPath(rect: bounds)) }
    shade.path = path.cgPath
    shade.fillColor = look == .window ? UIColor.black.withAlphaComponent(0.35).cgColor
                                      : UIColor.systemOrange.withAlphaComponent(0.15).cgColor
    rule.frame = CGRect(x: band.minX, y: band.maxY, width: band.width, height: 2)
    CATransaction.commit()
    accessibilityLabel = String(format: "%.0f %.0f %.0f %.0f", band.minX, band.minY, band.width, band.height)
  }

  @objc func dragged(_ g: UIPanGestureRecognizer) {
    if let v = pdfView { place(at: g.location(in: v)) }
  }

  @objc func hovered(_ g: UIHoverGestureRecognizer) {
    guard let v = pdfView, g.state == .began || g.state == .changed else { return }   // stays put when the Pencil lifts
    place(at: g.location(in: v))
  }

  /// A drag on the band moves the band only: the PDF view's own recognizers (box, highlight, text selection) wait.
  final class Drag: UIPanGestureRecognizer {
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
      guard let pdf = view?.superview else { return false }
      return other.view.map { $0.isDescendant(of: pdf) && !($0 is UIScrollView) && $0 !== view } == true
    }
  }
}
