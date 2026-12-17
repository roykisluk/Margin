import UIKit

/// The laser pointer: a red dot where the Pencil (or the Mac's mouse) is, with a trail that fades in half a second.
/// Nothing is saved; it takes no touches.
final class Laser: UIView {
  private let dot = CALayer()
  private var last: CGPoint?
  #if DEBUG
  private(set) var moves = 0   // for the UI tests
  #endif

  init() {
    super.init(frame: .zero)
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    isUserInteractionEnabled = false
    dot.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
    dot.cornerRadius = 7
    dot.backgroundColor = UIColor.systemRed.cgColor
    dot.shadowColor = UIColor.systemRed.cgColor
    dot.shadowRadius = 8
    dot.shadowOpacity = 1
    dot.shadowOffset = .zero
    dot.opacity = 0
    layer.addSublayer(dot)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func didMoveToSuperview() {
    super.didMoveToSuperview()
    frame = superview?.bounds ?? .zero
  }

  func move(to p: CGPoint) {
    superview?.bringSubviewToFront(self)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.position = p
    dot.opacity = 1
    CATransaction.commit()
    if let a = last, a != p { trail(from: a, to: p) }
    last = p
    #if DEBUG
    moves += 1
    #endif
  }

  func lift() {
    last = nil
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.duration = 0.3
    dot.opacity = 0
    dot.add(fade, forKey: "fade")
  }

  /// One segment of the trail, fading out and then removed.
  private func trail(from a: CGPoint, to b: CGPoint) {
    let s = CAShapeLayer()
    let path = UIBezierPath()
    path.move(to: a)
    path.addLine(to: b)
    s.path = path.cgPath
    s.strokeColor = UIColor.systemRed.withAlphaComponent(0.7).cgColor
    s.lineWidth = 6
    s.lineCap = .round
    s.opacity = 0
    layer.insertSublayer(s, below: dot)
    CATransaction.begin()
    CATransaction.setCompletionBlock { s.removeFromSuperlayer() }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.duration = 0.5
    s.add(fade, forKey: "fade")
    CATransaction.commit()
  }
}
