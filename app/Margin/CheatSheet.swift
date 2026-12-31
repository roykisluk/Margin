import SwiftUI
import MarginCore

/// What the app can do, on one page: the "?" in the bar, ⌘? or the Help menu. A popover; a sheet where an iPad's window is
/// narrow. It lists only what works on this device, and takes names and keys from the tables the app itself uses.
final class CheatSheet: UIHostingController<CheatList>, UIPopoverPresentationControllerDelegate {
  private weak var had: UIResponder?   // what had the keys (a live deck, a half-written note) gets them back

  static let name = "Cheat Sheet"
  static func button() -> UIBarButtonItem {
    UIBarButtonItem(title: name, image: UIImage(systemName: "questionmark.circle"), primaryAction: UIAction { _ in
      (UIApplication.shared.delegate as? AppDelegate)?.cheatSheet()   // not up the responder chain: on the Mac that led nowhere
    })
  }

  init(over top: UIViewController) {
    super.init(rootView: CheatList(sections: Self.sections()))
    modalPresentationStyle = .popover
    preferredContentSize = CGSize(width: CheatList.width, height: 900)   // as tall as there is room for
    guard let p = popoverPresentationController else { return }
    p.delegate = self
    p.adaptiveSheetPresentationController.prefersGrabberVisible = true
    let item = top.navigationItem.rightBarButtonItems?.first { $0.title == Self.name }
    if let item, top.navigationController?.isNavigationBarHidden == false { p.sourceItem = item } else {
      p.sourceView = top.view   // the bars are hidden
      p.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
      p.permittedArrowDirections = []
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  /// Never a sheet on the Mac: a click outside does not close one there.
  func adaptivePresentationStyle(for c: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
    ReaderController.mac ? .none : .automatic
  }

  override var canBecomeFirstResponder: Bool { true }
  override var keyCommands: [UIKeyCommand]? {
    let esc = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(close))
    esc.wantsPriorityOverSystemBehavior = true
    return [esc]
  }
  @objc private func close() { dismiss(animated: true) }

  override func viewDidAppear(_ animated: Bool) {
    had = UIResponder.first
    super.viewDidAppear(animated)
    becomeFirstResponder()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    had?.becomeFirstResponder()
  }

  // MARK: what it says

  typealias Row = (key: String, what: String)
  struct Section { let title: String; let rows: [Row] }

  static func sections() -> [Section] {
    let mac = ReaderController.mac
    var all = [
      Section(title: "Asking Claude", rows: [
        mac ? ("Drag on the page", "Ask about that part of it (while Box is on)") : ("Box, then drag", "Ask about that part of the page"),
        mac ? ("Select text (Box off)", "Right-click it, then Ask Claude") : ("Select text", "Ask Claude is first in its menu"),
        ("Return", "Send"),
        ("⇧ Return", "New line"),
      ] + (Ear.works ? [("The microphone in a chat", "Speak your question; send it by hand")] : []) + [
        ("In full", "The whole argument, step by step"),
        ("An older answer", "The button under it starts a branch there"),
        ("Select in an answer", "Ask about that passage"),
        (mac ? "Click a box" : "Tap a box", "Open its chat again"),
      ] + (ReaderController.relay == nil ? [] : [
        ("Marks on a document", "Pen, text or strikethrough: Claude changes its source when you turn the page or tap Send Marks (⌘ Return); Tools > Send Changes Automatically off: only then"),
        ("A box on a document", "Say what to change, or ask; Only Ask never changes the file"),
        ("Its edits", "In the chat: answer Claude, or undo"),
        ("Its reply on the page", "\(mac ? "Click" : "Tap") it to go to your marks, and Return to come back; swipe it up or middle-click it to close it"),
      ]) + (ReaderController.relay == nil || !Ear.works ? [] : [
        ("The phone button", "Talk with Claude while you mark the page; what you say into an answer comes next, and Skip ends it"),
      ])),
      Section(title: mac ? "Keyboard" : "With a keyboard", rows: [
        ("⌘ F", "Find in the PDF"),
        ("⌘ G", "Next match"),
        ("⇧ ⌘ G", "Match before"),
        ("⌘ +", "Zoom in"),
        ("⌘ -", "Zoom out"),
        ("⌘ 0", "Fit the width"),
        ("⌘ 1", "Scroll through the pages"),
        ("⌘ 2", "Slide mode: one page at a time"),
        ("⌘ C", "Copy the selected text"),
        ("⌘ Z", "Undo writing, a shape, a highlight or a strikethrough"),
        ("⇧ ⌘ Z", "Redo"),
        ("⌘ ?", "Help menu, with this sheet in it"),
      ] + (Ear.works ? [("⌘ D", "Dictate, or stop: also while you type")] : [])),
      Section(title: "Tools, and their letters on a keyboard", rows: ReaderController.offered(live: false).map { key, p in
        ("\(ReaderController.look(p).name) (\(key.uppercased()))", what(p))
      } + [("Esc", "Back to the start: Ask Box")] + (mac ? [] : [
        ("Pencil double tap", what(UIPencilInteraction.preferredTapAction)),
        ("Pencil squeeze", what(UIPencilInteraction.preferredSqueezeAction)),
      ])),
      Section(title: "Moving around", rows: (mac ? [
        ("Two fingers, pinch", "Scroll and zoom"),
      ] : [
        ("Two fingers, pinch", "Move and zoom the page, always"),
        ("One finger", "Scrolls up and down, or what Tools > Finger Drag says; Tools > Double Tap Zooms lets it zoom"),
        ("Tap the page", "Hide or show the bars, or what Tools > Finger Tap says"),
        ("Tap with two fingers", "Hide or show the bars, always"),
        ("Swipe from the right", "The chat"),
      ]) + [
        ("The page number", "\(mac ? "Click" : "Tap") it to bookmark the page, or go to a bookmark"),
        ("The chat's tabs", "The open chats; + starts one about the page, the clock and the list have them all"),
        ("The chat's edge", "Drag it to resize, or shut; \(mac ? "double click" : "double tap") to fill the window"),
        ("Line Guide", "In Tools: marks the line you read, or dims the rest"),
        ("Slide Mode", "In Tools: a swipe, a scroll or the arrow keys turn the page. Kept for slides and for other PDFs apart"),
        ("Room to Write", "In Tools: wider margins beside every page"),
      ]),
    ]
    if ReaderController.canBeLive {
      all.append(Section(title: "Live slides", rows: picks(live: true).filter { if case .shape = $0.pick { true } else { false } }
        .map { ($0.key.uppercased(), ReaderController.look($0.pick).name) }
        + LiveText.keys.map { (name($0.input, $0.flags), $0.what) } + [("Click a mark's dot", "What Claude did; reply, undo or clear")]))
    }
    return all
  }

  private static func name(_ input: String, _ flags: UIKeyModifierFlags) -> String {
    (flags.contains(.command) ? "⌘ " : "") + (flags.contains(.shift) ? "⇧ " : "") + (input == "\r" ? "Return" : input == UIKeyCommand.inputEscape ? "Esc" : input.uppercased())
  }

  private static func what(_ p: Pick) -> String {
    switch p {
    case .tool(.ask): "Draw a box and ask about it"
    case .tool(.highlight): "Drag over text; \(ReaderController.mac ? "click" : "tap") a highlight to recolour or delete it"
    case .tool(.strike): "Drag over text to cross it out; \(ReaderController.mac ? "click" : "tap") the line to recolour or delete it"
    case .tool(.pen): "Write on the page, in a colour and a width from Tools"
    case .tool(.text): ReaderController.mac ? "Click and type; click a text to change it, drag it to move" : "Tap and type; tap a text to change it, drag it to move"
    case .tool(.dictate): "\(ReaderController.mac ? "Click" : "Tap") and speak: a text there. Esc or a \(ReaderController.mac ? "click" : "tap") stops; for Hebrew, Tools > Spoken Language"
    case .tool(.eraser): "Rubs out strokes, texts, highlights and strikethroughs"
    case .tool(.laser): "A red dot to point with; nothing stays"
    case .shape: "Drag to draw one in the pen's colour and width"
    }
  }

  /// As `ReaderController.pencil` acts on it.
  private static func what(_ a: UIPencilPreferredAction) -> String {
    switch a {
    case .ignore: "Off in Settings > Apple Pencil"
    case .runSystemShortcut: "Runs your shortcut"
    case .switchEraser: "Eraser and back"
    case .switchPrevious: "The tool before"
    default: "Shows the tools"
    }
  }
}

struct CheatList: View {
  static let width: CGFloat = 520
  let sections: [CheatSheet.Section]
  @Environment(\.dynamicTypeSize) private var size
  @ScaledMetric(relativeTo: .subheadline) private var keys: CGFloat = 160

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 5) {
        ForEach(sections, id: \.title) { s in
          Text(s.title).font(.headline).padding(.top, 9).accessibilityAddTraits(.isHeader)
          ForEach(s.rows, id: \.key) { r in
            // side by side, but one over the other in the largest text sizes
            let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
            row {
              Text(r.key).fontWeight(.semibold).frame(width: size.isAccessibilitySize ? nil : keys, alignment: .leading)
              Text(r.what)
            }
            .font(.subheadline)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(r.key): \(r.what)")
            .accessibilityIdentifier("cheat")
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
    }
    .background(Color(.systemBackground).ignoresSafeArea())   // the popover's glass turns grey over a white page in dark mode
  }
}
