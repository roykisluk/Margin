import UIKit
import MarginCore

/// The palette a squeeze of the Pencil shows where it hovers: the tools (the current one filled), the colours, the
/// pen's widths and the line guide. Picking a tool closes it; the rest change in place.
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
      c.titleTextAttributesTransformer = .init { var a = $0; a.font = .preferredFont(forTextStyle: .caption1); return a }
      let b = UIButton(configuration: c, primaryAction: UIAction { _ in act() })
      b.isSelected = on   // also for the UI tests
      return b
    }
    stack.addArrangedSubview(row(Tool.allCases.map { t in
      let (name, icon) = ReaderController.toolNames[t]!
      return button(name, UIImage(systemName: icon), on: r.picked == .tool(t)) { [weak self] in
        r.tool = t
        self?.dismiss(animated: true)
      }
    }))
    stack.addArrangedSubview(row(ReaderController.colors.map { c in
      let dot = UIImage(systemName: c == r.color ? "checkmark.circle.fill" : "circle.fill")?
        .withTintColor(ReaderController.uiColor(c), renderingMode: .alwaysOriginal)
      return button(c.capitalized, dot, on: false) { [weak self] in r.color = c; self?.build() }
    }))
    stack.addArrangedSubview(row(ReaderController.inkWidths.map { w in
      button(w.formatted(), ReaderController.line(w), on: w == r.inkWidth) { [weak self] in r.inkWidth = w; self?.build() }
    }))
    let looks: [(LineGuide.Look, String)] = [(.off, "None"), (.ruler, "Ruler"), (.window, "Dim")]
    let follows: [(LineGuide.Follow, String)] = [(.drag, "Drag"), (.hover, "Follow")]
    stack.addArrangedSubview(row(looks.map { l, name in
      button(name, nil, on: r.guide.look == l) { [weak self] in r.guide.look = l; self?.build() }
    } + follows.map { f, name in
      button(name, nil, on: r.guide.follow == f) { [weak self] in r.guide.follow = f; self?.build() }
    }))
    view.layoutIfNeeded()
    preferredContentSize = CGSize(width: 560, height: stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height + 28)
  }
}
