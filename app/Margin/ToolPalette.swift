import UIKit
import MarginCore

/// The palette a squeeze of the Pencil shows where it hovers: the tools (the current one filled), what a
/// finger's tap does, the colours, the pen's width and the line guide. Picking a tool closes it; the rest change in place.
final class ToolPalette: UIViewController, UIPopoverPresentationControllerDelegate {
  weak var reader: ReaderController?
  let stack = UIStackView()

  init(_ reader: ReaderController) {
    self.reader = reader
    super.init(nibName: nil, bundle: nil)
    modalPresentationStyle = .popover
    popoverPresentationController?.delegate = self
  }
  required init?(coder: NSCoder) { fatalError() }

  /// A popover in compact width too, not a sheet over the page.
  func adaptivePresentationStyle(for c: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }

  override func viewDidLoad() {
    super.viewDidLoad()
    stack.axis = .vertical
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
    ])
    build()
  }

  func build() {
    guard let r = reader else { return }
    stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    func row(_ views: [UIView]) -> UIStackView {
      let s = UIStackView(arrangedSubviews: views)
      s.spacing = 8
      s.distribution = .fillEqually
      return s
    }
    func button(_ title: String, _ image: UIImage?, on: Bool, _ act: @escaping () -> Void) -> UIButton {
      var c = on ? UIButton.Configuration.filled() : .gray()
      c.image = image
      c.title = title
      c.imagePlacement = .top
      c.imagePadding = 4
      c.contentInsets.leading = 4   // eight tools in a row: "Highlight" must not wrap
      c.contentInsets.trailing = 4
      c.titleTextAttributesTransformer = .init { var a = $0; a.font = .preferredFont(forTextStyle: .caption1); return a }
      let b = UIButton(configuration: c, primaryAction: UIAction { _ in act() })
      b.isSelected = on   // also for the UI tests
      return b
    }
    /// Which of the two hands a row is for; the Mac has one.
    func title(_ s: String) {
      guard !ReaderController.mac else { return }
      let l = UILabel()
      l.text = s
      l.font = .preferredFont(forTextStyle: .caption1)
      l.textColor = .secondaryLabel
      stack.addArrangedSubview(l)
      stack.setCustomSpacing(4, after: l)
    }
    title("Pencil")
    stack.addArrangedSubview(row(Tool.allCases.filter { $0 != .dictate || Ear.works }.map { t in
      let (name, icon) = ReaderController.toolNames[t]!
      return button(t == .strike ? "Strike" : name, UIImage(systemName: icon), on: r.picked == .tool(t)) { [weak self] in
        r.tool = t
        self?.dismiss(animated: true)
      }
    }))
    if !ReaderController.mac {
      title("Finger's tap")
      stack.addArrangedSubview(row(ReaderController.taps.map { t in
        let (_, name, icon) = ReaderController.tapNames[t]!
        let b = button(name, UIImage(systemName: icon), on: t == r.fingerTap) { [weak self] in r.fingerTap = t; self?.build() }
        b.accessibilityLabel = "Finger: \(name)"
        return b
      }))
    }
    stack.addArrangedSubview(row(ReaderController.colors.map { c in
      let dot = UIImage(systemName: c == r.color ? "checkmark.circle.fill" : "circle.fill")?
        .withTintColor(ReaderController.uiColor(c), renderingMode: .alwaysOriginal)
      return button(c.capitalized, dot, on: false) { [weak self] in r.color = c; self?.build() }
    }))
    stack.addArrangedSubview(widths(r))
    let looks: [(LineGuide.Look, String)] = [(.off, "None"), (.ruler, "Ruler"), (.window, "Dim")]
    let follows: [(LineGuide.Follow, String)] = [(.drag, "Drag"), (.hover, "Follow")]
    stack.addArrangedSubview(row(looks.map { l, name in
      button(name, nil, on: r.guide.look == l) { [weak self] in r.guide.look = l; self?.build() }
    } + follows.map { f, name in
      button(name, nil, on: r.guide.follow == f) { [weak self] in r.guide.follow = f; self?.build() }
    }))
    view.layoutIfNeeded()
    preferredContentSize = CGSize(width: 650, height: stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height + 28)
  }

  /// The pen's width, in tenths of a point: a line that thick, the slider and the number. The slider runs on a logarithm, so half of it
  /// is for the thin ones.
  private func widths(_ r: ReaderController) -> UIStackView {
    let line = UIImageView(), number = UILabel(), slider = UISlider(), all = ReaderController.inkWidths
    func show() {
      line.image = ReaderController.line(r.inkWidth)
      number.text = r.inkWidth.formatted(.number.precision(.fractionLength(1)))
      slider.accessibilityValue = number.text
    }
    slider.minimumValue = Float(log(all.lowerBound))
    slider.maximumValue = Float(log(all.upperBound))
    slider.value = Float(log(r.inkWidth))
    slider.accessibilityLabel = "Pen Width"
    slider.addAction(UIAction { [weak slider] _ in
      guard let slider else { return }
      r.inkWidth = min(max((exp(Double(slider.value)) * 10).rounded() / 10, all.lowerBound), all.upperBound)
      show()
    }, for: .valueChanged)
    show()
    number.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
    line.tintColor = ReaderController.uiColor(r.color)
    line.contentMode = .center
    line.widthAnchor.constraint(equalToConstant: 36).isActive = true
    number.widthAnchor.constraint(equalToConstant: 28).isActive = true
    let s = UIStackView(arrangedSubviews: [line, slider, number])
    s.spacing = 10
    s.alignment = .center
    return s
  }
}
