import UIKit
import GameController
import UIKit.UIGestureRecognizerSubclass
import PDFKit
import PencilKit
import UniformTypeIdentifiers
import MarginCore

/// The PDF, its opening and place, and the two ways to mark a question: Ask Claude in the selection's menu, or a box
/// (the Pencil always draws one; a finger draws one after the Box button). On the Mac, Box is on from the start and stays
/// on: a click and drag draws a box, two fingers on the trackpad scroll; Box off gives back click and drag to select.
final class ReaderController: UIViewController, UIGestureRecognizerDelegate, UIPencilInteractionDelegate, UIPointerInteractionDelegate {
  let pdfView = PDFView()
  let thumbs = PDFThumbnailView()
  let note = UILabel()
  let recents = Recents()
  var current: Recent?
  var scoped: URL?                 // an in-place file: its access stays open while it is shown (PDFKit reads lazily)
  var scrolling: NSKeyValueObservation?
  var saveSoon: DispatchWorkItem?
  let pencilPan = BoxPan()
  let fingerPan = BoxPan()
  let highlightPan = BoxPan()   // the Highlight and Strikethrough tools: the Pencil, or the Mac's mouse, drags over text
  /// Pen and Eraser: alongside the page's canvas. The Eraser's drag also removes the highlights it passes over; on the Mac
  /// it keeps PDFKit's text selection from taking the mouse (the canvas's own drawing is not made to wait: `BoxPan`).
  let inkPan = BoxPan()
  let laserPan = BoxPan()
  lazy var laser = Laser()
  let boxView = UIView()
  lazy var guide = LineGuide(pdfView)
  let marks = PageMarks()
  lazy var sidebar = Sidebar(marks: marks)
  static let mac = ProcessInfo.processInfo.isMacCatalystApp
  /// Debug `-fingerPencil`: a finger works as the Pencil (two fingers scroll), so UI tests can drive the tools.
  #if DEBUG
  static let fingerPencil = CommandLine.arguments.contains("-fingerPencil")
  #else
  static let fingerPencil = false
  #endif
  static let pencilTypes: [UITouch.TouchType] = fingerPencil ? [.pencil, .direct] : [.pencil]
  lazy var boxItem = UIBarButtonItem(title: "Box", image: UIImage(systemName: "square.dashed"), primaryAction: UIAction { [weak self] _ in
    guard let self else { return }
    if live != nil { liveShape = liveShape == .box ? nil : .box } else if picked == .tool(.ask) { boxMode.toggle() } else { tool = .ask; boxMode = true }
  })

  // MARK: tools

  /// What the Pencil (and the Mac's mouse) does: Ask draws a question box, as before; the others annotate. A finger
  /// scrolls and selects in every tool.
  var history = ToolHistory()
  var tool: Tool {
    get { history.current }
    set {
      history.pick(newValue)
      if liveShape != nil { liveShape = nil } else { toolChanged() }
    }
  }
  /// The shape a drag draws: on a live deck a mark for Claude, elsewhere ink. nil: a drag does what the tool says.
  var liveShape: LiveShape? {
    didSet {
      if liveShape != nil { history.pick(.ask) }
      toolChanged()
    }
  }
  static let colors = ["yellow", "green", "pink", "blue"]
  /// The colour of the tool in hand. The highlighter has its own; the pen, the shapes, the texts and the strikethrough share one.
  var color: String {
    get { tool == .highlight ? highlightColor : inkColor }
    set {
      if tool == .highlight { highlightColor = newValue } else { inkColor = newValue }
      toolChanged()
      texts.recolor()
    }
  }
  private var inkColor = "blue", highlightColor = "yellow"
  static let inkWidths: ClosedRange<Double> = 0.9...9   // PencilKit draws no thinner pen
  /// The pen's width in page points, kept on this device.
  var inkWidth = min(max(UserDefaults.standard.object(forKey: "inkWidth") as? Double ?? 2.5, inkWidths.lowerBound), inkWidths.upperBound) {
    didSet { UserDefaults.standard.set(inkWidth, forKey: "inkWidth"); toolChanged() }
  }
  /// What a finger's tap on the page does, kept on this iPad.
  var fingerTap = UserDefaults.standard.string(forKey: "fingerTap").flatMap(FingerTap.init) ?? .bars {
    didSet { UserDefaults.standard.set(fingerTap.rawValue, forKey: "fingerTap") }
  }
  static let tapNames: [FingerTap: (name: String, short: String, icon: String)] = [
    .bars: ("Hide or Show the Bars", "Bars", "menubar.rectangle"), .dictate: ("Dictate", "Dictate", "mic"),
    .ask: ("Ask", "Ask", "square.dashed"), .text: ("Type Text", "Text", "character.cursor.ibeam")]
  static let dragNames: [FingerDrag: String] = [.none: "Nothing", .scroll: "Scroll Up and Down", .free: "Move the Page Freely"]
  static let taps = FingerTap.allCases.filter { $0 != .dictate || Ear.works }
  /// A width as a line that thick.
  static func line(_ width: Double) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 28, height: 12)).image { _ in
      UIBezierPath(roundedRect: CGRect(x: 0, y: 6 - width / 2, width: 28, height: width), cornerRadius: width / 2).fill()
    }.withRenderingMode(.alwaysTemplate)
  }
  /// Built each time it opens, so its checkmarks are current (a menu replaced while it closed lost its next pick).
  lazy var toolsItem = UIBarButtonItem(title: "Tools", image: UIImage(systemName: "pencil.tip.crop.circle"), menu: UIMenu(children: [
    UIDeferredMenuElement.uncached { [weak self] done in done(self?.toolsMenu() ?? []) },
  ]))

  func toolChanged() {
    if !putsText { texts.end() }
    texts.pan.isEnabled = putsText
    pencilPan.isEnabled = picked == .tool(.ask) && live == nil
    liveMarks.pan.isEnabled = liveShape != nil
    liveMarks.pan.allowedTouchTypes = (live != nil ? fingerPan : highlightPan).allowedTouchTypes   // in a paper a finger scrolls
    highlightPan.isEnabled = tool == .highlight || tool == .strike
    inkPan.isEnabled = tool == .pen || tool == .eraser
    laserPan.isEnabled = tool == .laser
    showPointer()
    boxMode = picked == .tool(.ask) && Self.mac && live == nil   // also sets the scroll pan's touches for the tool
    switch tool {
    case .pen: marks.pen = PKInkingTool(.pen, color: Self.uiColor(color, ink: true), width: inkWidth)
    case .eraser: marks.pen = PKEraserTool(.vector)
    default: marks.pen = nil
    }
  }

  /// In the Text tool the pointer is the vertical line that text editors have.
  private lazy var beam = UIPointerInteraction(delegate: self)
  private func showPointer() {
    beam.invalidate()
    #if targetEnvironment(macCatalyst)
    // as in `Grip`: Catalyst shows no pointer shapes of its own
    if pointer != nil, tool == .text { NSCursor.iBeam.set() } else if beamed { NSCursor.arrow.set() }
    beamed = pointer != nil && tool == .text
    #endif
  }
  private var beamed = false
  func pointerInteraction(_ i: UIPointerInteraction, regionFor request: UIPointerRegionRequest, defaultRegion: UIPointerRegion) -> UIPointerRegion? {
    tool == .text ? defaultRegion : nil
  }
  func pointerInteraction(_ i: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
    UIPointerStyle(shape: .verticalBeam(length: min(60, max(16, TextTool.size * 1.2 * pdfView.scaleFactor))))
  }

  /// A tap with the tool in hand puts a text on the page, typed or spoken.
  private var putsText: Bool { tool == .text || tool == .dictate }

  static let toolNames: [Tool: (String, String)] = [.ask: ("Ask Box", "square.dashed"), .highlight: ("Highlight", "highlighter"), .strike: ("Strikethrough", "strikethrough"),
                                                    .pen: ("Pen", "pencil.tip"), .text: ("Text", "character.cursor.ibeam"), .dictate: ("Dictate", "mic"), .eraser: ("Eraser", "eraser"),
                                                    .laser: ("Laser", "light.max")]

  static let shapeIcons: [LiveShape: String] = [.arrow: "arrow.up.right", .line: "line.diagonal", .draw: "scribble",
                                                .circle: "circle", .box: "square.dashed"]
  static func look(_ p: Pick) -> (name: String, icon: String) {
    switch p {
    case .tool(let t): toolNames[t]!
    case .shape(let s): (s.rawValue.capitalized, shapeIcons[s]!)
    }
  }

  /// Without Dictate where nothing can be heard.
  static func offered(live: Bool) -> [(key: Character, pick: Pick)] { picks(live: live).filter { $0.pick != .tool(.dictate) || Ear.works } }

  /// The tool or the shape in use.
  var picked: Pick {
    get { liveShape.map(Pick.shape) ?? .tool(tool) }
    set { switch newValue { case .tool(let t): tool = t; case .shape(let s): liveShape = s } }
  }

  // MARK: the letters

  /// One letter picks a tool or a shape (`picks`), Esc goes back to where a PDF starts: only while no text has the keys. The
  /// letters are read as presses, not as key commands, which know what was typed and not which key it was.
  override var canBecomeFirstResponder: Bool { true }
  private var keysAreOurs: Bool {
    pdfView.document != nil && liveMarks.card?.input.isFirstResponder != true && presentedViewController == nil && !textHasKeys
  }

  /// The letters are the reader's again: after a drag on the page, and when the chat closes.
  func takeKeys() { if !typing, presentedViewController == nil, !isFirstResponder { becomeFirstResponder() } }
  @objc private func keysAfterDrag(_ g: UIGestureRecognizer) { if g.state == .began { texts.end(); takeKeys() } }

  override var keyCommands: [UIKeyCommand]? {
    var all: [UIKeyCommand] = []
    if Ear.works, pdfView.document != nil, presentedViewController == nil {   // also while a text has the keys
      all.append(UIKeyCommand(title: "Dictate", action: #selector(dictate), input: "d", modifierFlags: .command))
    }
    all.append(UIKeyCommand(input: "=", modifierFlags: .command, action: #selector(zoomIn)))   // ⌘ + without ⇧; the menu has the rest
    if editor != nil || live != nil, !chatHasKeys, presentedViewController == nil {   // also while a text has the keys; the chat's box sends itself
      let send = UIKeyCommand(title: "Send Changes", action: #selector(sendChanges), input: "\r", modifierFlags: .command)
      send.wantsPriorityOverSystemBehavior = true
      all.append(send)
    }
    if onePage, keysAreOurs, !typing {
      let turns = [(UIKeyCommand.inputLeftArrow, #selector(pageBack)), (UIKeyCommand.inputUpArrow, #selector(pageBack)), (UIKeyCommand.inputPageUp, #selector(pageBack)),
                   (UIKeyCommand.inputRightArrow, #selector(pageOn)), (UIKeyCommand.inputDownArrow, #selector(pageOn)), (UIKeyCommand.inputPageDown, #selector(pageOn)), (" ", #selector(pageOn))]
      all += turns.map { key, act in
        let k = UIKeyCommand(input: key, modifierFlags: [], action: act)
        k.wantsPriorityOverSystemBehavior = true   // or they scroll, or move the focus
        return k
      }
    }
    let start = picked == .tool(.ask) && boxMode == Self.mac   // nothing to put away: Esc stays the system's
    guard dictation.on || keysAreOurs && (live != nil || !start) else { return all }
    let esc = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapeKey))
    esc.wantsPriorityOverSystemBehavior = true   // or it may mean Back
    return all + [esc]
  }
  @objc private func dictate() { dictation.toggle(typing: true) }
  @objc private func sendChanges() { if let editor { editor.sendAll() } else { liveMarks.sendAll() } }

  /// Tools, and Send Marks held.
  var autoAction: UIAction {
    UIAction(title: "Send Changes Automatically", subtitle: live != nil ? "Off: Return keeps a note, ⌘ Return sends all" : "When you turn the page. ⌘ Return sends at once",
             image: UIImage(systemName: "paperplane"), state: Editor.auto ? .on : .off) { [weak self] _ in
      Editor.auto.toggle()
      self?.showBarItems()   // a live deck has Send Marks only while notes are kept
      self?.editor?.moved()
      if Editor.auto { self?.liveMarks.sendKept() }
      self?.liveMarks.refresh()
    }
  }

  /// Words corrected and suggested while typing, in every box: the system's own ways, or none of them.
  static var typingHelp: Bool {
    get { UserDefaults.standard.object(forKey: "typingHelp") == nil || UserDefaults.standard.bool(forKey: "typingHelp") }
    set { UserDefaults.standard.set(newValue, forKey: "typingHelp") }
  }
  static func setHelp(_ v: UITextView) {
    v.autocorrectionType = typingHelp ? .default : .no
    v.spellCheckingType = typingHelp ? .default : .no
    v.inlinePredictionType = typingHelp ? .default : .no
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard keysAreOurs, let k = presses.first?.key, k.modifierFlags.isDisjoint(with: [.command, .control, .alternate]) else {
      return super.pressesBegan(presses, with: event)
    }
    // V picks Dictate as the other letters do; it speaks at once into a text that is open and on a live deck, and stops
    if Ear.works, letter(typed: k.charactersIgnoringModifiers, key: k.keyCode.rawValue) == dictationKey, typing || live != nil {
      return dictation.toggle(typing: true)
    }
    guard !typing, let p = pick(typed: k.charactersIgnoringModifiers, key: k.keyCode.rawValue, live: live != nil), p != .tool(.dictate) || Ear.works else {
      return super.pressesBegan(presses, with: event)
    }
    picked = p
    if p == .tool(.ask) { boxMode = true }   // on an iPad a finger draws the box too, as after the Box button
  }

  /// ⌘C, ⌘F and ⌘G (the Edit menu's): the PDF view answers them only while something in it has the keys.
  override func copy(_ sender: Any?) { pdfView.copy(sender) }
  override func find(_ sender: Any?) { pdfView.findInteraction.presentFindNavigator(showingReplace: false) }
  override func findNext(_ sender: Any?) { pdfView.findInteraction.findNext() }
  override func findPrevious(_ sender: Any?) { pdfView.findInteraction.findPrevious() }

  /// The search field, or the chat. The PDF's own view counts as text too, but nothing is typed there.
  private var textHasKeys: Bool {
    guard let v = UIResponder.first as? UIView else { return false }
    return chatHasKeys || v is UITextInput && !v.isDescendant(of: pdfView)
  }

  /// Asked by place, not by type: for its ask box the web view itself answers, which is no `UITextInput`.
  private var chatHasKeys: Bool { (UIResponder.first as? UIView)?.isDescendant(of: panel.view) == true }

  @objc private func escapeKey() {
    if dictation.stop(typing: true) { return }
    if liveMarks.draft != nil { liveMarks.cancel() } else if !liveMarks.closeBubble() { tool = .ask }
  }

  func toolsMenu() -> [UIMenuElement] {
    let tools = Self.offered(live: live != nil).map { key, p in
      let (name, icon) = Self.look(p)
      return UIAction(title: "\(name) (\(key.uppercased()))", image: UIImage(systemName: icon), state: p == picked ? .on : .off) { [weak self] _ in
        self?.picked = p
      }
    }
    let colors = Self.colors.map { c in
      UIAction(title: c.capitalized, image: UIImage(systemName: "circle.fill")?.withTintColor(Self.uiColor(c), renderingMode: .alwaysOriginal),
               state: c == color ? .on : .off) { [weak self] _ in self?.color = c }
    }
    // a menu holds no slider: the palette has it
    let widths = UIAction(title: "Pen Width", subtitle: inkWidth.formatted(), image: Self.line(inkWidth)) { [weak self] _ in self?.showPalette(at: nil) }
    let roomy = UIAction(title: "Room to Write Beside Pages", image: UIImage(systemName: "arrow.left.and.right.square"),
                         state: room ? .on : .off) { [weak self] _ in self?.room.toggle() }
    let looks: [(LineGuide.Look, String)] = [(.off, "Off"), (.ruler, "Ruler"), (.window, "Dim Around Line")]
    let follows: [(LineGuide.Follow, String)] = [(.drag, "Drag It"), (.hover, Self.mac ? "Follow the Mouse" : "Follow the Pencil")]
    let line = UIMenu(title: "Line Guide", image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward"), children: [
      UIMenu(options: .displayInline, children: looks.map { l, name in
        UIAction(title: name, state: guide.look == l ? .on : .off) { [weak self] _ in self?.guide.look = l }
      }),
      UIMenu(options: .displayInline, children: follows.map { f, name in
        UIAction(title: name, state: guide.follow == f ? .on : .off) { [weak self] _ in self?.guide.follow = f }
      }),
    ])
    let taps = UIMenu(title: "Finger Tap", subtitle: Self.tapNames[fingerTap]!.name, image: UIImage(systemName: "hand.tap"), children: Self.taps.map { t in
      UIAction(title: Self.tapNames[t]!.name, state: t == fingerTap ? .on : .off) { [weak self] _ in self?.fingerTap = t }
    })
    let drags = UIMenu(title: "Finger Drag", subtitle: Self.dragNames[fingerDrag]!, image: UIImage(systemName: "hand.draw"), children: FingerDrag.allCases.map { d in
      UIAction(title: Self.dragNames[d]!, state: d == fingerDrag ? .on : .off) { [weak self] _ in self?.fingerDrag = d }
    })
    let twice = UIAction(title: "Double Tap Zooms", image: UIImage(systemName: "plus.magnifyingglass"), state: doubleTapZooms ? .on : .off) { [weak self] _ in
      self?.doubleTapZooms.toggle()
    }
    let single = UIAction(title: "Slide Mode", subtitle: "One page at a time", image: UIImage(systemName: "rectangle.on.rectangle"), state: onePage ? .on : .off) { [weak self] _ in
      self.map { $0.setOnePage(!$0.onePage) }
    }
    let help = UIAction(title: "Correct and Suggest Words", image: UIImage(systemName: "textformat.abc.dottedunderline"), state: Self.typingHelp ? .on : .off) { [weak self] _ in
      Self.typingHelp.toggle()
      guard let self else { return }
      for v in [texts.input, liveMarks.card?.input].compactMap({ $0 }) { Self.setHelp(v); v.reloadInputViews() }
      panel.call("help", Self.typingHelp)
    }
    let send = editor != nil || live != nil ? [autoAction] : []
    return [UIMenu(options: .displayInline, children: tools), UIMenu(options: .displayInline, children: colors),
            UIMenu(options: .displayInline, children: send + [single, widths, roomy, line, help] + (Self.mac ? [] : [taps, drags, twice]) + (Ear.works ? [dictation.languages] : []))]
  }

  /// The Pencil's double tap and squeeze do what the person chose for them in Settings > Apple Pencil: switch to the
  /// Eraser and back, go back to the tool before, or show the palette (where the Pencil hovers, else under Tools).
  func pencilInteraction(_ i: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
    pencil(UIPencilInteraction.preferredTapAction, at: tap.hoverPose?.location)
  }

  func pencilInteraction(_ i: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
    guard squeeze.phase == .ended else { return }
    pencil(UIPencilInteraction.preferredSqueezeAction, at: squeeze.hoverPose?.location)
  }

  func pencil(_ action: UIPencilPreferredAction, at p: CGPoint?) {
    if let open = presentedViewController as? ToolPalette { return open.dismiss(animated: true) }   // a second squeeze closes it
    switch action {
    case .ignore, .runSystemShortcut: return   // the system runs the shortcut itself
    case .switchEraser: if tool == .eraser { history.back(); toolChanged() } else { tool = .eraser }
    case .switchPrevious: history.back(); toolChanged()
    default: showPalette(at: p)   // the contextual palette, the colours, the ink's attributes: all in the palette
    }
  }

  func showPalette(at p: CGPoint?) {
    guard presentedViewController == nil else { return }
    let palette = ToolPalette(self)
    if let p {
      palette.popoverPresentationController?.sourceView = view
      palette.popoverPresentationController?.sourceRect = CGRect(origin: p, size: .zero)
    } else {
      palette.popoverPresentationController?.sourceItem = toolsItem
    }
    present(palette, animated: true)
  }

  /// A highlighter's colour; `ink`: the pen's, darker, so writing reads on white.
  static func uiColor(_ name: String, ink: Bool = false) -> UIColor {
    let k = ink ? 0.6 : 1.0
    switch name {
    case "green": return UIColor(red: 0.45 * k, green: 0.85 * k, blue: 0.4 * k, alpha: 1)
    case "pink": return UIColor(red: 1 * k, green: 0.5 * k, blue: 0.7 * k, alpha: 1)
    case "blue": return UIColor(red: 0.4 * k, green: 0.65 * k, blue: 1 * k, alpha: 1)
    default: return UIColor(red: 1 * k, green: 0.85 * k, blue: 0.2 * k, alpha: 1)
    }
  }

  /// Box mode: one finger draws the next box, two fingers scroll and pinch. It turns itself off after a box, except
  /// on the Mac.
  var boxMode = false {
    didSet {
      assert(scrollPan != nil, "PDFKit's scroll view moved: two fingers would not scroll in Box mode")
      fingerPan.isEnabled = boxMode
      setTouches()
      boxItem.isSelected = boxMode || liveShape == .box
    }
  }

  /// What one finger may do to the page (Tools menu, kept on this iPad); two always move and zoom it. At first one finger only scrolls, so
  /// a zoomed page does not slide sideways under it. Not on the Mac, whose trackpad scrolls with two anyway.
  var fingerDrag: FingerDrag {
    get { Self.mac ? .free : UserDefaults.standard.string(forKey: "fingerDrag").flatMap(FingerDrag.init) ?? .scroll }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "fingerDrag"); setTouches() }
  }
  /// PDFKit's double tap, the only zoom with one finger.
  var doubleTapZooms: Bool {
    get { Self.mac || UserDefaults.standard.bool(forKey: "doubleTapZooms") }
    set { UserDefaults.standard.set(newValue, forKey: "doubleTapZooms"); setTouches() }
  }
  private var doubleTaps: [UIGestureRecognizer] = []   // PDFKit's: a zoom with one finger
  /// In their place, and it does nothing: as two single taps it hid the bars and showed them again, which moved the page.
  private let noDoubleTap = UITapGestureRecognizer()

  private func setTouches() {
    // on the Mac a mouse drag annotates in the other tools, so there too it must not also scroll
    scrollPan?.minimumNumberOfTouches = fingerDrag == .none || boxMode || (live != nil && liveShape != nil) || (Self.mac && picked != .tool(.ask)) || Self.fingerPencil ? 2 : 1
    doubleTaps.forEach { $0.isEnabled = doubleTapZooms }
    flipPan.isEnabled = onePage
    flipPan.minimumNumberOfTouches = scrollPan?.minimumNumberOfTouches ?? 1
    noDoubleTap.isEnabled = !doubleTapZooms
  }

  // ponytail: PDFKit's own scroll view, found by type; PDFView has no API for it. Recheck after each iPadOS update.
  var scrollPan: UIPanGestureRecognizer? {
    (pdfView.subviews.first { $0 is UIScrollView } as? UIScrollView)?.panGestureRecognizer
  }

  /// On the Mac the page is always drawn for a Retina screen, and an ordinary one shows it at half that size. PDFKit's tiles do that by
  /// leaving out every second pixel (`nearest`), which gives jagged letters; here they take the average. Its tile class is found by name:
  /// recheck after a macOS update. If it is gone, nothing changes.
  private static let smoothTiles: Void = {
    guard mac, let tile = NSClassFromString("PDFPageLayerTile") as? CALayer.Type else { return }
    typealias Set = @convention(c) (CALayer, Selector, NSString) -> Void
    let name = #selector(setter: CALayer.minificationFilter)
    guard let m = class_getInstanceMethod(tile, name) else { return }
    let old = unsafeBitCast(method_getImplementation(m), to: Set.self)
    let new: @convention(block) (CALayer, NSString) -> Void = { l, _ in old(l, name, CALayerContentsFilter.linear.rawValue as NSString) }
    class_replaceMethod(tile, name, imp_implementationWithBlock(new), method_getTypeEncoding(m))
  }()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    _ = Self.smoothTiles   // before the first page
    pdfView.autoScales = true
    pdfView.displayMode = .singlePageContinuous
    pdfView.isFindInteractionEnabled = true
    pdfView.pageOverlayViewProvider = marks
    marks.undo = undo
    NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdfView, queue: .main) { [weak self] _ in
      guard let self else { return }
      marks.scale = pdfView.scaleFactor
      guide.update()
      liveMarks.place()
      texts.place()
    }
    NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
      DispatchQueue.main.async { self?.pageTurned() }   // a new build shows its first page before it is back at its place
    }
    marks.onOpen = { [weak self] id, _ in
      guard let self, let pdf = current?.id, let q = store.load(pdf).first(where: { $0.id == id }) else { return }
      openChat(q)
    }
    sidebar.onPick = { [weak self] q in
      guard let self, let page = pdfView.document?.page(at: q.page) else { return }
      pdfView.go(to: page)
      marks.onOpen(q.id, page)
    }
    sidebar.edits = { [weak self] in self?.editor?.talks ?? [] }
    sidebar.onEdit = { [weak self] in self?.openTalk($0.id) }
    sidebar.onUndo = { [weak self] in self?.editor?.undo($0) }
    marks.onChange = { [weak self] in self?.sidebar.reload() }
    marks.onWrite = { [weak self] page in self?.call?.wrote(page); self?.editor?.wrote(page); self?.editor?.moved() }
    marks.onHighlightTap = { [weak self] h, v in self?.editHighlight(h, from: v) }
    marks.onInk = { [weak self] page, data in
      guard let self, let pdf = current?.id else { return }
      try? annotations.saveInk(PageInk(page: page, data: data), pdf)
    }
    marks.onLiveTap = { [weak self] id in self?.liveMarks.tapped(id) }
    panel.onMessage = { [weak self] in self?.handle($0) }
    if !Self.typingHelp { panel.call("help", false) }
    setUpColumn()
    _ = GCKeyboard.coalesced   // the first look only starts the search for keyboards (`readyToType`)

    for (g, types) in [(pencilPan, Self.pencilTypes), (fingerPan, [.direct, .indirectPointer])] {
      g.allowedTouchTypes = types.map { $0.rawValue as NSNumber }
      g.maximumNumberOfTouches = 1
      g.addTarget(self, action: #selector(drawBox))
      pdfView.addGestureRecognizer(g)
    }
    fingerPan.isEnabled = false
    fingerPan.wins = true
    highlightPan.allowedTouchTypes = (Self.pencilTypes + [.indirectPointer]).map { $0.rawValue as NSNumber }
    highlightPan.maximumNumberOfTouches = 1
    highlightPan.wins = true   // else PDFKit's own text selection (handles, loupe, menu) took over the drag as well
    highlightPan.isEnabled = false
    highlightPan.addTarget(self, action: #selector(dragHighlight))
    pdfView.addGestureRecognizer(highlightPan)
    inkPan.allowedTouchTypes = highlightPan.allowedTouchTypes
    inkPan.wins = Self.mac || Self.fingerPencil   // so the UI tests draw the way the Mac's mouse does
    inkPan.isEnabled = false
    inkPan.delegate = self   // with the canvas's own drawing, not instead of it
    inkPan.addTarget(self, action: #selector(eraseHighlights))
    pdfView.addGestureRecognizer(inkPan)
    laserPan.allowedTouchTypes = highlightPan.allowedTouchTypes
    laserPan.maximumNumberOfTouches = 1
    laserPan.wins = true   // the laser only points: it never selects text, even with the Pencil held still
    laserPan.isEnabled = false
    laserPan.addTarget(self, action: #selector(pointLaser))
    pdfView.addGestureRecognizer(laserPan)
    liveMarks.pan.maximumNumberOfTouches = 1
    liveMarks.pan.wins = true
    liveMarks.pan.isEnabled = false
    pdfView.addGestureRecognizer(liveMarks.pan)
    texts.pan.allowedTouchTypes = (Self.pencilTypes + [.direct, .indirectPointer]).map { $0.rawValue as NSNumber }
    texts.pan.delegate = self
    pdfView.addGestureRecognizer(texts.pan)
    flipPan.allowedScrollTypesMask = .all
    flipPan.delegate = self
    pdfView.addGestureRecognizer(flipPan)
    for g in [pencilPan, fingerPan, highlightPan, inkPan, laserPan, liveMarks.pan] { g.addTarget(self, action: #selector(keysAfterDrag)) }
    view.addSubview(laser)
    boxView.layer.borderColor = UIColor.systemBlue.cgColor
    boxView.layer.borderWidth = 2
    boxView.backgroundColor = .systemBlue.withAlphaComponent(0.08)
    boxView.isUserInteractionEnabled = false
    boxView.isHidden = true
    pdfView.addSubview(boxView)
    pdfView.addSubview(guide)

    thumbs.layoutMode = .horizontal
    thumbs.thumbnailSize = CGSize(width: 44, height: 58)
    thumbs.backgroundColor = .secondarySystemBackground
    thumbs.isHidden = true
    note.numberOfLines = 0
    note.textAlignment = .center
    note.textColor = .secondaryLabel
    note.accessibilityIdentifier = "note"
    for v in [thumbs, note, editBar] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
    returnButton.translatesAutoresizingMaskIntoConstraints = false
    view.insertSubview(returnButton, belowSubview: column)
    pageButton.translatesAutoresizingMaskIntoConstraints = false
    view.insertSubview(pageButton, belowSubview: column)
    view.insertSubview(editBar, belowSubview: column)   // where the column covers the page, not over the chat's own buttons
    for b in [callBar, dictation.bar] { b.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(b) }   // always in sight, so over the column, but below the chat's buttons
    let g = view.safeAreaLayoutGuide
    let cardTop = editBar.topAnchor.constraint(equalTo: g.topAnchor, constant: 8)
    cardTop.priority = .defaultLow   // `cardBelow` and `editBelow` win, and do not squeeze the bar above
    let callWide = callBar.widthAnchor.constraint(equalToConstant: 300)   // all of it, or the bar would change with every word
    callWide.priority = .defaultHigh
    NSLayoutConstraint.activate([
      thumbs.leadingAnchor.constraint(equalTo: g.leadingAnchor), thumbs.trailingAnchor.constraint(equalTo: g.trailingAnchor),
      thumbs.bottomAnchor.constraint(equalTo: g.bottomAnchor), thumbs.heightAnchor.constraint(equalToConstant: 76),
      note.centerXAnchor.constraint(equalTo: g.centerXAnchor), note.centerYAnchor.constraint(equalTo: g.centerYAnchor),
      note.widthAnchor.constraint(lessThanOrEqualTo: g.widthAnchor, multiplier: 0.7),
      editBar.trailingAnchor.constraint(equalTo: pdfView.trailingAnchor, constant: -12), cardTop,
      editBar.leadingAnchor.constraint(greaterThanOrEqualTo: pdfView.leadingAnchor, constant: 12),
      editBar.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
      dictation.bar.centerXAnchor.constraint(equalTo: pdfView.centerXAnchor), dictation.bar.topAnchor.constraint(equalTo: g.topAnchor, constant: 60),
      dictation.bar.widthAnchor.constraint(lessThanOrEqualTo: pdfView.widthAnchor, multiplier: 0.8),
      returnButton.centerXAnchor.constraint(equalTo: pdfView.centerXAnchor), returnButton.bottomAnchor.constraint(equalTo: thumbs.topAnchor, constant: -8),
      callBar.trailingAnchor.constraint(equalTo: pdfView.trailingAnchor, constant: -12), callTop, callWide,
      pageButton.leadingAnchor.constraint(equalTo: pdfView.safeAreaLayoutGuide.leadingAnchor, constant: 12), pageLow,
      callBar.leadingAnchor.constraint(greaterThanOrEqualTo: pdfView.leadingAnchor, constant: 12),
    ])

    // A tap on the page hides or shows the bars, unless it is the tap that clears a selection; while the column is
    // open, a tap or a click on the page closes it instead.
    barsTap.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
    click.allowedTouchTypes = [UITouch.TouchType.indirectPointer.rawValue as NSNumber]
    pageTap.allowedTouchTypes = [UITouch.TouchType.direct, .pencil, .indirectPointer].map { $0.rawValue as NSNumber }
    for g in [barsTap, click, pageTap] { g.delegate = self; pdfView.addGestureRecognizer(g) }
    noDoubleTap.numberOfTapsRequired = 2
    noDoubleTap.allowedTouchTypes = barsTap.allowedTouchTypes
    noDoubleTap.cancelsTouchesInView = false
    pdfView.addGestureRecognizer(noDoubleTap)
    barsTap.require(toFail: noDoubleTap)
    barsTap.require(toFail: pageTap)   // a tap on a box opens it and leaves the bars and the column alone
    click.require(toFail: pageTap)
    if Self.mac {
      boxMode = true
      let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
      hover.delegate = self   // beside the line guide's
      pdfView.addGestureRecognizer(hover)
    } else {
      twoFingerTap.numberOfTouchesRequired = 2
      twoFingerTap.delegate = self
      pdfView.addGestureRecognizer(twoFingerTap)
      pdfView.addInteraction(beam)
      let pencil = UIPencilInteraction()
      pencil.delegate = self
      view.addInteraction(pencil)
    }

    barItems = [   // the first is the rightmost, above the column
      UIBarButtonItem(title: "Chat", image: UIImage(systemName: "text.bubble"), primaryAction: UIAction { [weak self] _ in
        guard let self else { return }
        if columnOpen { setColumn(false) } else { fillColumn(); setColumn(true) { [weak self] in self?.readyToType(new: self?.chat?.turns.isEmpty == true) } }
      }),
      boxItem,
      toolsItem,
      undoItem,
      UIBarButtonItem(title: "Find", image: UIImage(systemName: "magnifyingglass"), primaryAction: UIAction { [weak self] _ in
        self?.pdfView.findInteraction.presentFindNavigator(showingReplace: false)
      }),
      UIBarButtonItem(title: "Pages", image: UIImage(systemName: "square.grid.3x1.below.line.grid.1x2"),
                      primaryAction: UIAction { [weak self] _ in self?.showPages(self?.thumbs.isHidden == true) }),
      CheatSheet.button(),
    ]
    showBarItems()
  }

  // MARK: edit mode

  var barItems: [UIBarButtonItem] = []
  let editBar = EditBar()
  /// Set while a document the relay builds is shown: the pen's marks on it are edits (`Editor`).
  var editor: Editor? {
    didSet {
      guard editor !== oldValue else { return }
      editBar.hide()
      showBarItems()
    }
  }
  /// In a narrow window UIKit puts what does not fit behind "…", from the right: there the chat button and Send come first, on
  /// the left.
  func showBarItems() {
    let send = (editor != nil || live != nil && !Editor.auto ? [sendItem] : []) + (canCall ? [callItem] : [])
    var barItems = barItems
    if Ear.works, live != nil { barItems.insert(dictation.item, at: 3) }   // a live deck has no chat and no Dictate tool
    navigationItem.rightBarButtonItems = traitCollection.horizontalSizeClass == .compact
      ? (barItems[..<1] + send + barItems[1...]).reversed() : barItems.dropLast(3) + send + barItems.suffix(3)   // before Find
  }
  /// The talk with Claude under way (`Call`), for a PDF and not for a live deck, whose session answers for itself.
  var call: Call? {
    didSet {
      callItem.image = UIImage(systemName: call == nil ? "phone" : "phone.down.fill")
      callItem.title = call == nil ? "Call Claude" : "End Call"
      if call == nil {
        editor?.moved()   // marks waited for the call's words
        panel.call("call", Call.Line?.none)
      }
      showOpen()   // its phone button comes or goes
    }
  }
  let callBar = EditBar("call")
  private lazy var callTop = callBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8)
  private lazy var editBelow = editBar.topAnchor.constraint(equalTo: callBar.bottomAnchor, constant: 8)
  private var canCall: Bool { Ear.works && Self.relay != nil && live == nil }
  lazy var callItem = UIBarButtonItem(title: "Call Claude", image: UIImage(systemName: "phone"), primaryAction: UIAction { [weak self] _ in
    self?.toggleCall()
  })
  func toggleCall() { if let call { call.end() } else if current != nil, canCall { call = Call(self) } }
  /// Kept once made: an edit may still be under way when its document is opened again.
  var editors: [String: Editor] = [:]
  lazy var sendItem = UIBarButtonItem(title: "Send Marks", image: UIImage(systemName: "paperplane"), primaryAction: UIAction { [weak self] _ in
    self?.sendChanges()
  }, menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self.map { $0.editor?.menu() ?? [$0.autoAction] } ?? []) }]))

  func findEditor(_ document: String) -> Editor? {
    if let e = editors[document] { return e }
    guard let relay = Self.relay else { return nil }
    let e = Editor(document, reader: self, relay: EditRelay(base: relay, session: Self.session))
    editors[document] = e
    return e
  }

  /// Opens a document the relay builds: the last build at once if there is one here (`Editor.opened` then asks for a newer
  /// one), else after the relay has sent it.
  func openDocument(_ document: String, name: String? = nil) {
    opening += 1
    let id = documentID(document), file = Editor.file(id), name = name ?? documentName(document), turn = opening
    func go() { load(file, name: name, bookmark: nil, ownFile: file.lastPathComponent, scoped: false, document: document) }
    if FileManager.default.fileExists(atPath: file.path) { return go() }
    guard let relay = Self.relay else { return say("Editing needs the relay (MARGIN_RELAY).") }
    say("Building \(name)…")
    Task {
      do {
        try await EditRelay(base: relay, session: Self.session).pdf(document).write(to: file, options: .atomic)
        if awaited(turn), current == nil { go() }   // still waiting for it, not back in the library or reading
      } catch { say(error is AskError ? Self.plain(error) : "Could not open \(name): \(error.localizedDescription)") }
    }
  }

  /// The page in the middle of the view, from 0.
  var middlePage: Int? {
    guard let doc = pdfView.document, let p = pdfView.page(for: CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.midY), nearest: true)
    else { return nil }
    return doc.index(for: p)
  }

  /// The person is writing (or has just stopped), scrolling or zooming.
  var busy: Bool {
    let sv = scrollPan?.view as? UIScrollView
    return marks.writing || texts.typing || liveMarks.drawing || Date().timeIntervalSince(marks.lastWrite) < 1.5
      || sv.map { $0.isTracking || $0.isDecelerating || $0.isZooming } ?? false
  }

  /// What belongs to the pages of a document that was built again moves along with them, in the saved files: its ink,
  /// texts and strikethroughs (less those `gone` says were acted on, by `Editor.key`), highlights and questions. Returns the pages
  /// that have ink, texts or strikethroughs now.
  @discardableResult func movePages(id: String, map to: (Int) -> Int, gone: (Int, String) -> Bool = { _, _ in false }) -> Set<Int> {
    let saved = annotations.load(id)
    var ink: [Int: PKDrawing] = [:]
    for (p, i) in saved.ink.sorted(by: { $0.key < $1.key }) {
      guard var d = try? PKDrawing(data: i.data) else { continue }
      d.strokes.removeAll { gone(p, Editor.key($0)) }
      if !d.strokes.isEmpty { ink[to(p)] = ink[to(p)].map { $0.appending(d) } ?? d }
    }
    for p in Set(saved.ink.keys).union(ink.keys) {
      let d = ink[p]?.dataRepresentation() ?? Data()
      if d != (saved.ink[p]?.data ?? Data()) { try? annotations.saveInk(PageInk(page: p, data: d), id) }
    }
    var marked = Set(ink.keys)
    for var h in saved.highlights {
      if h.strike == true {
        if gone(h.page, Editor.key(h)) { try? annotations.delete(h, id); continue }
        marked.insert(to(h.page))
      }
      if to(h.page) == h.page { continue }
      h.page = to(h.page); h.updatedAt = Date()
      try? annotations.save(h, id)
    }
    for var t in saved.texts {
      if gone(t.page, Editor.key(t)) { try? annotations.delete(t, id); continue }
      marked.insert(to(t.page))
      if to(t.page) == t.page { continue }
      t.page = to(t.page); t.updatedAt = Date()
      try? annotations.save(t, id)
    }
    for var b in saved.bookmarks where to(b.page) != b.page {
      b.page = to(b.page); b.updatedAt = Date()
      try? annotations.save(b, id)
    }
    for var e in saved.edits where to(e.page) != e.page {
      e.page = to(e.page); e.updatedAt = Date()
      try? annotations.save(e, id)
    }
    for var q in store.load(id) where to(q.page) != q.page {
      q.page = to(q.page); q.updatedAt = Date()
      try? store.save(q, id)
    }
    return marked
  }

  // MARK: live slides

  /// Set while a deck that a Claude Code session on this Mac rebuilds is shown (`LiveDeck`).
  var live: LiveDeck? {
    didSet {
      guard live !== oldValue else { return }
      oldValue?.close()
      editBar.hide()
      liveShape = nil
      liveMarks.reset()
      showBarItems()
    }
  }
  /// On the Mac only, where the session is; the UI tests' `-live` turns it on in the simulator.
  static var canBeLive = mac
  lazy var liveMarks = LiveMarks(self)
  lazy var texts = TextTool(self)
  lazy var dictation = Dictation(self)
  private lazy var cardBelow = editBar.topAnchor.constraint(equalTo: dictation.bar.bottomAnchor, constant: 8)
  /// Claude's reply is below the call's bar, and beside dictation's, or below it where both do not fit.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    callTop.constant = columnOpen && columnW.constant >= view.bounds.width ? 60 : 8   // below the buttons of a chat that covers the page
    editBelow.isActive = !callBar.isHidden
    cardBelow.isActive = !dictation.bar.isHidden && !editBar.isHidden && editBar.frame.minX < dictation.bar.frame.maxX + 8
  }
  /// Where the mouse is over the page: a new box for dictation opens there.
  private(set) var pointer: CGPoint?
  @objc private func hovered(_ g: UIHoverGestureRecognizer) {
    pointer = [.began, .changed].contains(g.state) ? g.location(in: pdfView) : nil
    showPointer()
  }

  func openLive(_ id: String) {
    let folder = LiveFolder(LiveDeck.root.appendingPathComponent(id))
    let name = recents.list.first { $0.id == id }?.name ?? folder.info().map { documentName($0.main) } ?? "Slides"
    guard !FileManager.default.fileExists(atPath: folder.pdf.path) else {
      return load(folder.pdf, name: name, bookmark: nil, ownFile: nil, scoped: false, live: id)
    }
    unbuilt = id
    Task {   // until its first build, or until the person goes back
      while unbuilt == id, !FileManager.default.fileExists(atPath: folder.pdf.path) {
        let info = folder.info()
        say("\(name) has not been built yet." + (info?.error.map { "\n\nThe deck does not build:\n\($0.prefix(800))" }
          ?? (LiveDeck.hears(info) ? "" : " No Claude Code session is building it: type /live there.")))
        try? await Task.sleep(for: .milliseconds(500))
      }
      if unbuilt == id { unbuilt = nil; openLive(id) }
    }
  }
  /// A live deck that was opened before its first build, and is waited for.
  private var unbuilt: String?

  /// Something is being typed at a mark or on the page, or spoken: a new build waits, and letters pick nothing.
  var typing: Bool { liveMarks.typing || texts.typing || dictation.on }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    becomeFirstResponder()   // the letters pick tools
  }

  /// A new build of the shown document takes its place, at the same place; `page`: where each old page is now. The open
  /// question and an answer being written move along.
  func replace(_ doc: PDFDocument, page: (Int) -> Int) {
    guard let id = current?.id else { return }
    show(doc, title: title ?? "")
    recents.update(id) { $0.page = page($0.page) }
    if let b = back { back?.page = page(b.page) }
    if let c = chat { chat?.page = page(c.page) }
    if let r = run, r.pdf == id { r.q.page = page(r.q.page) }
    if let r = recents.list.first(where: { $0.id == id }) { fill(r) }
  }

  /// What was saved for the PDF just shown: its questions, highlights, ink and place.
  func fill(_ r: Recent) {
    current = r
    marks.questions = store.load(r.id)
    let a = annotations.load(r.id)
    marks.highlights = a.highlights
    marks.texts = a.texts
    marks.ink = a.ink.mapValues(\.data)
    restore(r)
    bookmarks = a.bookmarks
    editor = r.document.flatMap { findEditor($0) }
    if live?.id != r.live { live = r.live.map { LiveDeck($0, folder: LiveFolder(LiveDeck.root.appendingPathComponent($0)), reader: self) } }
    fetchMarks(r.id)
  }

  /// Back to the library: keep the place, and show nothing of this PDF the next time the reader is pushed.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    dictation.leave()
    if isMovingFromParent { call?.end("The call has ended: its document was closed.") }
    texts.end()
    savePlace()
    marks.flush()
    if isMovingFromParent { editor?.leave(); liveMarks.leave(); forgetBack() }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    guard isMovingFromParent else { return }
    setColumn(false, animated: false)
    if editor != nil { editor = nil; tool = .ask }   // the pen was edit mode's choice
    live = nil
    callBar.hide()
    unbuilt = nil
    current = nil
    marks.questions = []
    marks.highlights = []
    marks.texts = []
    marks.ink = [:]
    bookmarks = []
    pdfView.document = nil
    title = nil
  }

  // MARK: bars

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
    g !== edgePan && g !== columnPan && g !== gripPan
  }

  /// A tap that stops a gliding scroll only stops it: it neither toggles the bars nor closes the column.
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    if g === flipPan { return touch.type == .direct && !(touch.view is LineGuide) }   // a mouse's drag marks or selects; its scroll is no touch
    if g === texts.pan { return marks.text(at: touch.location(in: pdfView), in: pdfView) != nil }   // elsewhere a finger scrolls
    // in Pen the Pencil writes: a dot over a box or a highlight is ink, not a tap (a finger tap still opens them)
    let pencil = touch.type == .pencil || (Self.fingerPencil && touch.type == .direct)
    if g === pageTap, tool == .pen, pencil { return false }
    if g === pageTap { finger = touch.type == .direct && !pencil }
    return (g === pageTap || !(touch.view is PageMarks.Mark || touch.view is PageMarks.Shade)) && !(g is UITapGestureRecognizer && (scrollPan?.view as? UIScrollView)?.isDecelerating == true)
  }

  func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    if g === edgePan || g === gripPan || g === texts.pan || g === twoFingerTap || g is UIHoverGestureRecognizer { return true }
    if g === flipPan { return g.numberOfTouches == 0 || (pdfView.currentSelection?.string ?? "").isEmpty }   // else it may move a selection's end
    if g === pageTap { return putsText || texts.typing || marks.hit(at: g.location(in: pdfView), in: pdfView) != nil }
    if g === columnPan {   // only a drag to the right; up and down scroll the list or the chat
      let v = columnPan.velocity(in: view)
      return v.x > abs(v.y)
    }
    return (!(boxMode || (live != nil && liveShape != nil)) || g === click) && (pdfView.currentSelection?.string ?? "").isEmpty
  }

  /// The page's and the column's own scrolling wait until a drag is known not to move the column, or a text.
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
    (g === texts.pan && (other === scrollPan || other === flipPan)) || (g === edgePan || g === columnPan) && other is UIPanGestureRecognizer && other !== edgePan && other !== columnPan
      && other !== gripPan
  }

  /// A tap on a question's box opens it, in every tool and with a finger, the Pencil or the pointer (in Pen, not the
  /// Pencil: there it writes). A tap on a highlight offers its colours and Delete; with the Eraser it deletes it at
  /// once. PDFKit's own single taps (links) wait until it fails, so a tap on a box over a link only opens the box.
  lazy var pageTap = UITapGestureRecognizer(target: self, action: #selector(tapPage))

  @objc func tapPage(_ g: UITapGestureRecognizer) {
    let p = g.location(in: pdfView), hit = marks.hit(at: p, in: pdfView)
    if dictation.stop() { return }
    if texts.typing { return texts.end() }   // this click only ends it
    if putsText {
      if finger, hit == nil, fingerTap != .bars { return tapFinger(at: p) }
      return tool == .text ? texts.tap(at: p) : dictation.start(at: p)
    }
    if let v = hit as? PageText {
      if tool == .eraser { changeTexts(remove: [v.box], name: "Erase Text") } else { texts.open(v.box) }
    } else if let b = hit as? LiveBubble {
      b.onTap()
    } else if let m = hit as? PageMarks.Mark {
      m.onTap()
    } else if let v = hit as? PageMarks.Shade {
      if tool == .eraser { changeHighlights(remove: [v.highlight], name: "Erase \(Self.noun(v.highlight))") } else { v.onTap() }
    }
  }

  private var finger = false   // `pageTap`'s touch: not the Pencil or a pointer

  /// A finger's tap beside the marks does what Tools > Finger Tap says, and stops dictation. What is open over the page closes
  /// first, as ever. Two fingers always hide or show the bars: one finger may do something else, and nothing else here takes them.
  @objc private func tapBars(_ g: UITapGestureRecognizer) { if !dictation.stop() { tapFinger(at: g.location(in: pdfView)) } }
  lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(toggleBars))

  private func tapFinger(at p: CGPoint) {
    if fingerTap == .bars || columnOpen || liveMarks.openID != nil { return toggleBars() }
    if let page = pdfView.page(for: p, nearest: false), page.annotation(at: pdfView.convert(p, to: page))?.type == "Link" { return }   // it opens
    switch fingerTap {
    case .dictate where Ear.works: dictation.start(at: p)   // a text there, as the Dictate tool does
    case .ask: ask(at: p)
    case .text: texts.tap(at: p)
    default: toggleBars()
    }
  }

  @objc func toggleBars() {
    if liveMarks.closeBubble() { return }
    if columnOpen { return setColumn(false) }
    guard let nav = navigationController else { return }
    let hide = !nav.isNavigationBarHidden
    holdY = onePage ? nil : (scrollPan?.view as? UIScrollView)?.contentOffset.y   // one page is fitted again
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.holdY = nil }
    nav.setNavigationBarHidden(hide, animated: true)
    if hide { showPages(false) }
    setNeedsStatusBarAppearanceUpdate()
  }

  /// The strip of page thumbnails is tied to the PDF only while it shows. Hidden but tied, its layout went to the page
  /// its scrubber held, and the PDF jumped a page at a time, several pages in a row, while scrolling and just after
  /// opening (PDFKit's `PDFIconsView _updateScrubberForPageIndex:goToPage:`; iPadOS 27.2 simulator).
  func showPages(_ on: Bool) {
    thumbs.pdfView = on ? pdfView : nil
    thumbs.isHidden = !on
    pageLow.constant = on ? -84 : -8   // above the strip
  }

  override var prefersStatusBarHidden: Bool { navigationController?.isNavigationBarHidden ?? false }

  // MARK: opening

  static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

  /// Every way in ends here. A copy handed over (Mail; `inPlace` false) moves into the app's documents; a file opened
  /// in place is remembered by bookmark.
  func open(_ url: URL, inPlace: Bool) {
    if inPlace {
      let ok = url.startAccessingSecurityScopedResource()
      load(url, name: Self.name(url), bookmark: try? url.bookmarkData(), ownFile: nil, scoped: ok)
    } else {
      let fm = FileManager.default
      var dest = Self.documents.appendingPathComponent(url.lastPathComponent)
      var n = 2
      while fm.fileExists(atPath: dest.path) {
        dest = Self.documents.appendingPathComponent("\(Self.name(url)) \(n).pdf"); n += 1
      }
      do { try fm.moveItem(at: url, to: dest) } catch {
        do { try fm.copyItem(at: url, to: dest) } catch { return say("Could not keep a copy of \(Self.name(url)).") }
      }
      load(dest, name: Self.name(dest), bookmark: nil, ownFile: dest.lastPathComponent, scoped: false)
    }
  }

  /// From this device's own file if it is there, else from the shared folder's copy (a paper from the other device, or
  /// one whose file went away here).
  func open(_ r: Recent) {
    let quiet = reopening
    reopening = false
    if let d = r.document { return openDocument(d, name: r.name) }
    if let l = r.live { return openLive(l) }
    if let f = r.ownFile, FileManager.default.fileExists(atPath: Self.documents.appendingPathComponent(f).path) {
      load(Self.documents.appendingPathComponent(f), name: r.name, bookmark: nil, ownFile: f, scoped: false, from: r, quiet: quiet)
    } else if let b = r.bookmark, case var stale = false, let url = try? URL(resolvingBookmarkData: b, bookmarkDataIsStale: &stale) {
      let ok = url.startAccessingSecurityScopedResource()
      load(url, name: r.name, bookmark: stale ? (try? url.bookmarkData()) ?? b : b, ownFile: nil, scoped: ok, from: r, quiet: quiet)
    } else if let m = mirrored(r.id) {
      load(m, name: r.name, bookmark: nil, ownFile: nil, scoped: false)   // a failure here removes nothing
    } else if r.ownFile != nil || r.bookmark != nil {
      gone(r, quiet: quiet)
    } else {
      say("\(r.name) is not in the shared folder yet. Open it once on the device that has it.")
    }
  }

  // MARK: the shared folder's copies of the PDFs

  /// `<shared folder>/PDFs/<pdfID>.pdf`: a copy of every PDF in the library, so the other device can open it.
  func mirrorURL(_ id: String) -> URL? { store.shared?.appendingPathComponent("PDFs/\(id).pdf") }

  /// The copy, if it is there, or iCloud's placeholder for it (reading it through a coordinator downloads it).
  func mirrored(_ id: String) -> URL? {
    guard let m = mirrorURL(id) else { return nil }
    let placeholder = m.deletingLastPathComponent().appendingPathComponent(".\(m.lastPathComponent).icloud")
    let fm = FileManager.default
    return fm.fileExists(atPath: m.path) || fm.fileExists(atPath: placeholder.path) ? m : nil
  }

  /// Writes the copy once, off the main thread; a PDF is never changed, so a copy there is never written again. A
  /// shared folder that is gone is not made.
  func mirror(_ id: String, _ data: Data) {
    guard let shared = store.shared, let dest = mirrorURL(id), mirrored(id) == nil else { return }
    DispatchQueue.global(qos: .utility).async {
      let fm = FileManager.default
      guard fm.fileExists(atPath: shared.path) else { return }
      try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
      var err: NSError?
      NSFileCoordinator().coordinate(writingItemAt: dest, options: [], error: &err) { u in try? data.write(to: u) }
    }
  }

  /// Copies every paper of the library that has no copy there yet: at launch, and when a folder is picked.
  func mirrorAll() {
    guard store.shared != nil else { return }
    // a document comes from the relay on every device, and a live deck stays on this Mac
    for r in recents.list where r.document == nil && r.live == nil && mirrored(r.id) == nil {
      var url: URL?
      if let f = r.ownFile { url = Self.documents.appendingPathComponent(f) }
      else if let b = r.bookmark, case var stale = false { url = try? URL(resolvingBookmarkData: b, bookmarkDataIsStale: &stale) }
      guard let url else { continue }
      let ok = r.bookmark != nil && url.startAccessingSecurityScopedResource()
      DispatchQueue.global(qos: .utility).async { [self] in
        var data: Data?, err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in data = try? Data(contentsOf: u) }
        if ok { url.stopAccessingSecurityScopedResource() }
        DispatchQueue.main.async { [self] in if let data { mirror(r.id, data) } }
      }
    }
  }

  static func name(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

  /// A change to the entry of the next PDF opened, made before it is shown (Carrel opens a slide's page). Used once:
  /// taken by the next `load`, even one that fails.
  var adjust: ((inout Recent) -> Void)?

  /// Counts what was opened, so that a slow one does not come up over what was opened after it, or in a reader that was left.
  private var opening = 0
  private func awaited(_ turn: Int) -> Bool { turn == opening && navigationController?.viewControllers.contains(self) == true }

  /// Gets the marks of the PDF shown that are still in iCloud, off the main thread, and shows them once they are here.
  private func fetchMarks(_ id: String) {
    guard store.isWaiting(id) else { return }
    let store = self.store
    DispatchQueue.global(qos: .userInitiated).async {
      store.download(id)
      DispatchQueue.main.async { [self] in
        if current?.id == id, !store.isWaiting(id) { reloadAnnotations() }   // still waiting: offline, tried again at the next opening
      }
    }
  }

  /// Reads through `NSFileCoordinator`, off the main thread: a file still in iCloud downloads first.
  /// `document`: it is that document's build, so its key is the document's, not the PDF's own. `live`: a live deck's, by its folder.
  func load(_ url: URL, name: String, bookmark: Data?, ownFile: String?, scoped ok: Bool, from: Recent? = nil, quiet: Bool = false,
            document: String? = nil, live folder: String? = nil) {
    let adjust = self.adjust
    self.adjust = nil
    unbuilt = nil
    opening += 1
    let turn = opening, store = self.store
    let downloading = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?
      .ubiquitousItemDownloadingStatus.map { $0 != .current } ?? false
    if downloading { say("Downloading \(name)…") }
    DispatchQueue.global(qos: .userInitiated).async {
      var doc: PDFDocument?, data: Data?, err: NSError?, id: String?, pages: [LiveDeck.Page] = []
      NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
        doc = PDFDocument(url: u)
        data = try? Data(contentsOf: u, options: .mappedIfSafe)
        // A PDF without its own ID is hashed: here, not on the main thread. A locked one waits for its password.
        if let doc, let data, !doc.isLocked { id = pdfID(doc.documentRef!, data: data) }
        if folder != nil, let data { pages = LiveDeck.pages(data) ?? [] }
      }
      // Its marks first, so that nothing is drawn over ink that has not arrived; but not for ever: `fetchMarks` brings the rest.
      if let id = folder ?? document.map(documentID) ?? id, store.isWaiting(id) {
        DispatchQueue.main.async { [self] in if awaited(turn) { say("Getting the marks on \(name) from iCloud…") } }
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async { store.download(id); done.signal() }
        _ = done.wait(timeout: .now() + 10)
      }
      DispatchQueue.main.async { [self] in
        guard awaited(turn) else {   // the person went back, or opened something else
          if ok { url.stopAccessingSecurityScopedResource() }
          if let id, data != nil, document == nil, folder == nil, !recents.list.contains(where: { $0.id == id }) {
            recents.opened(Recent(id: id, name: name, bookmark: bookmark, ownFile: ownFile))   // a new one is in the library all the same
          }
          return
        }
        guard let doc, let data else {
          if ok { url.stopAccessingSecurityScopedResource() }
          if let from { return gone(from, quiet: quiet) }
          return say("Could not open \(name).")
        }
        unlock(doc, name: name) { [self] in
          let id = folder ?? document.map(documentID) ?? id ?? pdfID(doc.documentRef!, data: data)
          if let old = recents.list.first(where: { $0.id == id })?.ownFile, old != ownFile {   // one copy is enough
            try? FileManager.default.removeItem(at: Self.documents.appendingPathComponent(old))
          }
          if let s = scoped, s != url { s.stopAccessingSecurityScopedResource() }
          scoped = ok ? url : nil
          var new = Recent(id: id, name: name, bookmark: bookmark, ownFile: ownFile)
          new.document = document
          new.live = folder
          var r = recents.opened(new)
          if let adjust {
            recents.update(id, adjust)
            r = recents.list.first { $0.id == id } ?? r
          }
          if folder != nil, !pages.isEmpty {   // built again while it was closed: its marks and place follow
            if live?.id == id { liveMarks.leave(); savePlace(); marks.flush(); live = nil }
            let to = LiveDeck.catchUp(id, pages, self)
            recents.update(id) { $0.page = to($0.page) }
            r = recents.list.first { $0.id == id } ?? r
          }
          if document == nil, folder == nil { mirror(id, data) }
          show(doc, title: r.name)
          fill(r)
          if let editor {
            tool = .pen
            editor.opened()
          }
          if let live {
            tool = .ask
            live.opened(data, pages)
            becomeFirstResponder()
          }
        }
      }
    }
  }

  /// A password-protected PDF asks until it opens or the person cancels.
  func unlock(_ doc: PDFDocument, name: String, then: @escaping () -> Void) {
    guard doc.isLocked else { return then() }
    let a = UIAlertController(title: "\(name) is locked", message: "Enter its password.", preferredStyle: .alert)
    a.addTextField { $0.isSecureTextEntry = true; $0.accessibilityIdentifier = "password" }
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [self] _ in say("\(name) is locked.") })
    a.addAction(UIAlertAction(title: "Open", style: .default) { [self] _ in
      doc.unlock(withPassword: a.textFields?.first?.text ?? "")
      unlock(doc, name: name, then: then)
    })
    present(a, animated: true)
  }

  /// Set just before the PDF opened last is opened at launch: if it cannot be read then (offline, not downloaded), the
  /// app goes back to the library and removes nothing the person did not open by hand (a removal reaches every device).
  var reopening = false

  /// A file that is gone: say so, drop it from the library and go back there.
  func gone(_ r: Recent, quiet: Bool = false) {
    if quiet {   // after the push that follows the launch's open
      DispatchQueue.main.async { [self] in navigationController?.popToRootViewController(animated: false) }
      return
    }
    recents.remove(r.id)
    let a = UIAlertController(title: "\(r.name) was moved or deleted", message: nil, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default) { [self] _ in navigationController?.popViewController(animated: true) })
    DispatchQueue.main.async { [self] in present(a, animated: true) }
  }

  func say(_ text: String) {
    note.text = text
    note.isHidden = false
  }

  func show(_ doc: PDFDocument, title: String) {
    liveMarks.leave()
    texts.end()   // while `current` still names its PDF
    savePlace()
    marks.flush()   // to the PDF it was drawn on: `current` still names it
    showPages(false)   // a strip left open from the last PDF would move this one as it opens
    current = nil
    note.isHidden = true
    undo.removeAllActions()   // its steps belong to the last PDF's pages
    undoChanged()
    boxes = [:]
    setRoom(doc, room)
    pdfView.document = doc
    pdfView.displayMode = UserDefaults.standard.bool(forKey: pagesKey) ? .singlePage : .singlePageContinuous
    marks.scale = pdfView.scaleFactor
    self.title = title
    hookPDFView()
  }

  /// What is attached to PDFKit's own scroll view and recognizers, which another document or display mode may replace.
  private func hookPDFView() {
    // The Pencil draws boxes; it never scrolls.
    scrollPan?.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { $0.rawValue as NSNumber }
    // ponytail: PDFKit's double tap (zoom), found by type in its views; it would also hide the bars. Recheck after
    // iPadOS updates (`testDoubleTapKeepsBars`).
    func twice(_ v: UIView) -> [UIGestureRecognizer] {
      (v.gestureRecognizers ?? []).filter { $0 !== noDoubleTap && ($0 as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 }
        + v.subviews.flatMap(twice)
    }
    doubleTaps = twice(pdfView)
    doubleTaps.forEach { barsTap.require(toFail: $0) }
    setTouches()
    func singleTaps(_ v: UIView) -> [UIGestureRecognizer] {
      (v.gestureRecognizers ?? []).filter { ($0 as? UITapGestureRecognizer)?.numberOfTapsRequired == 1 }
        + v.subviews.flatMap(singleTaps)
    }
    singleTaps(pdfView).filter { $0 !== barsTap && $0 !== click && $0 !== pageTap }.forEach { $0.require(toFail: pageTap) }
    scrollPan?.removeTarget(self, action: #selector(lockAxis))
    scrollPan?.addTarget(self, action: #selector(lockAxis))
    scrolling = (pdfView.subviews.first { $0 is UIScrollView } as? UIScrollView)?.observe(\.contentOffset) { [weak self] sv, _ in
      self?.keepAxes(sv)
      self?.guide.update()
      self?.liveMarks.place()
      self?.texts.place()
      DispatchQueue.main.async { self?.placeChanged() }
    }
  }

  // MARK: one page at a time (slide mode)

  /// Tools > Slide Mode, or ⌘2 and ⌘1 as in Preview: a swipe, a scroll or an arrow key turns the page. Kept on this device, for
  /// slides (pages wider than tall) and for other PDFs apart.
  var onePage: Bool { pdfView.displayMode == .singlePage }
  private var pagesKey: String {
    guard let b = boxes[0]?.crop, let p = pdfView.document?.page(at: 0) else { return "onePage.pages" }
    return (p.rotation % 180 == 0 ? b.width > b.height : b.height > b.width) ? "onePage.slides" : "onePage.pages"
  }
  private lazy var flipPan = UIPanGestureRecognizer(target: self, action: #selector(flipped))
  private var mayFlip = (back: false, on: false, left: false, right: false)

  @objc func scrollPages() { setOnePage(false) }
  @objc func singlePage() { setOnePage(true) }

  func setOnePage(_ on: Bool) {
    guard on != onePage, var r = current, let doc = pdfView.document, let middle = middlePage else { return }
    let seen = pdfView.bounds.inset(by: pdfView.safeAreaInsets)   // several slides may be in view: the first one that is mostly there
    let i = pdfView.visiblePages.map { doc.index(for: $0) }.sorted().first { n in
      guard let f = doc.page(at: n).map(shownFrame) else { return false }
      return f.intersection(seen).height > f.height / 2
    } ?? middle
    UserDefaults.standard.set(on, forKey: pagesKey)
    texts.end()
    pdfView.displayMode = on ? .singlePage : .singlePageContinuous
    hookPDFView()
    (r.page, r.y, r.scale) = (i, 0, 0)
    restore(r)
    placeChanged()
  }

  @objc private func pageBack() { flip(-1) }
  @objc private func pageOn() { flip(1) }
  private func flip(_ by: Int) {
    guard let doc = pdfView.document, let now = pdfView.currentPage, case let i = doc.index(for: now) + by, (0..<doc.pageCount).contains(i), let page = doc.page(at: i) else { return }
    texts.end()
    pdfView.go(to: page)
  }

  /// One turn for each drag or scroll. On a page zoomed past the view it first moves the page: only one begun at the page's edge turns it.
  @objc private func flipped(_ g: UIPanGestureRecognizer) {
    guard let sv = scrollPan?.view as? UIScrollView else { return }
    if g.state == .began, let page = pdfView.currentPage {   // by where the page is, not by offsets: PDFKit puts a small one in the middle in its own way
      let f = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page), seen = pdfView.bounds.inset(by: pdfView.safeAreaInsets).insetBy(dx: -2, dy: -2)
      mayFlip = (f.minY >= seen.minY, f.maxY <= seen.maxY, f.minX >= seen.minX, f.maxX <= seen.maxX)
    }
    if sv.isZooming || g.numberOfTouches > g.minimumNumberOfTouches { mayFlip = (false, false, false, false) }
    guard g.state == .changed || g.state == .ended else { return }
    let d = g.translation(in: pdfView), across = abs(d.x) > abs(d.y), way = across ? d.x : d.y
    guard abs(way) > (g.numberOfTouches == 0 ? 20 : 40), way < 0 ? (across ? mayFlip.right : mayFlip.on) : (across ? mayFlip.left : mayFlip.back) else { return }
    mayFlip = (false, false, false, false)
    flip(way < 0 ? 1 : -1)
  }

  /// PDFKit shows another page, by whatever led to it; the scroll view may not have moved for it.
  private func pageTurned() {
    guard onePage, current != nil, let page = pdfView.currentPage, let i = pdfView.document?.index(for: page) else { return }
    liveMarks.turned(to: i)
    guide.update()
    liveMarks.place()
    texts.place()
    placeChanged()
  }

  // MARK: scrolling

  /// The x a mostly vertical drag started at, kept while the finger is down and while the scroll glides on afterwards.
  /// PDFKit's scroll view has UIKit's directional lock on already, but a drag that starts about 30 degrees off
  /// vertical still moved sideways on a page zoomed only a little past the width.
  var lockedX: CGFloat?
  /// The y the page stays at while the bars slide in or out. Without it the page jumped by the bars' height: the
  /// scroll view's top inset follows the bars, and its offset moved with it.
  var holdY: CGFloat?

  /// Decided once, when a drag begins: more down than across locks it to vertical; anything else pans freely. Where one finger only
  /// scrolls (`fingerDrag`), it is always locked and two never are.
  @objc func lockAxis(_ g: UIPanGestureRecognizer) {
    guard g.state == .began, let sv = g.view as? UIScrollView else { return }
    let v = g.velocity(in: sv)   // the translation is still zero here
    let down = fingerDrag == .scroll && g.numberOfTouches > 0 ? g.numberOfTouches == 1 : abs(v.y) > abs(v.x)   // a trackpad's scroll has no touches
    lockedX = down ? sv.contentOffset.x : nil
    holdY = nil
  }

  private var keeping = false

  /// Called on every change of the scroll view's offset, its own included. A pinch drops the lock (zooming moves x on purpose).
  func keepAxes(_ sv: UIScrollView) {
    guard !keeping else { return }   // UIKit rounds an offset to whole pixels, so it may never be the one asked for: asking again has no end
    keeping = true
    defer { keeping = false }
    if sv.isZooming {
      lockedX = nil
    } else if fingerDrag == .scroll, lockedX == nil, sv.isDragging, sv.panGestureRecognizer.numberOfTouches == 1 {
      lockedX = sv.contentOffset.x   // the second finger was lifted
    }
    if let x = lockedX, sv.isTracking || sv.isDecelerating, sv.contentOffset.x != x { sv.contentOffset.x = x }
    if let y = holdY, !sv.isTracking {
      let top = -sv.adjustedContentInset.top
      let y = min(max(y, top), max(top, sv.contentSize.height + sv.adjustedContentInset.bottom - sv.bounds.height))
      if sv.contentOffset.y != y { sv.contentOffset.y = y }
    }
  }

  // MARK: room beside the pages

  /// Room to write beside the pages (Tools menu, kept for next time): each page is shown wider by `roomShare` of its
  /// width on both sides, white like the page, so the Pencil can write in the margin of a PDF that has none. Only the
  /// PDF in memory changes (its pages' crop and media boxes); the file is never written. Off by default: it makes the
  /// page smaller at fit width.
  static let roomShare: CGFloat = 0.3
  var room: Bool {
    get { UserDefaults.standard.bool(forKey: "writingRoom") }
    set {
      UserDefaults.standard.set(newValue, forKey: "writingRoom")
      guard let doc = pdfView.document else { return }
      marks.flush()   // ink still waiting is in the old room's points
      keepingPlace {
        setRoom(doc, newValue)
        pdfView.layoutDocumentView()
      }
      undo.removeAllActions()   // the canvases' steps are in the old room's points
      undoChanged()
    }
  }
  /// Each page's own crop and media boxes, from before any room was added.
  var boxes: [Int: (crop: CGRect, media: CGRect)] = [:]

  func setRoom(_ doc: PDFDocument, _ on: Bool) {
    for i in 0..<doc.pageCount {
      guard let p = doc.page(at: i) else { continue }
      let o = boxes[i] ?? (crop: p.bounds(for: .cropBox), media: p.bounds(for: .mediaBox))
      boxes[i] = o
      Self.widen(p, crop: o.crop, media: o.media, by: on ? Self.roomShare : 0)
    }
    marks.room = on ? Self.roomShare : 0
  }

  /// Across the page as shown: a turned page grows along its own height.
  static func widen(_ p: PDFPage, crop: CGRect, media: CGRect, by k: CGFloat) {
    let crop = p.rotation % 180 == 0 ? crop.insetBy(dx: -crop.width * k, dy: 0) : crop.insetBy(dx: 0, dy: -crop.height * k)
    p.setBounds(media.union(crop), for: .mediaBox)
    p.setBounds(crop, for: .cropBox)
  }

  /// The page itself (without the room) in the PDF view's points: questions and highlights are fractions of it.
  func shownFrame(_ page: PDFPage) -> CGRect {
    let crop = pdfView.document.flatMap { boxes[$0.index(for: page)]?.crop } ?? page.bounds(for: .cropBox)
    return pdfView.convert(crop, from: page)
  }

  // MARK: place

  /// Saved 1 s after scrolling stops, and when the app goes to the background.
  func placeChanged() {
    saveSoon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.savePlace() }
    saveSoon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    showPageNumber()
    editor?.moved()
    dictation.scrolled()
    #if DEBUG
    _ = marksProbe
    _ = followProbe
    _ = answerProbe
    _ = branchProbe
    _ = toolProbe
    _ = pencilProbes
    _ = laserProbe
    _ = highlightsProbe
    _ = textsProbe
    _ = inkProbe
    _ = buildProbe
    _ = liveProbes
    placeLabel.text = place().map { String(format: "%d %.0f %.2f", $0.page, $0.y.rounded() + 0, $0.scale) }   // + 0: no "-0"
    #endif
  }

  /// The page under the top of the view (below the bars) and how far down it the view starts, in the page's points as
  /// shown, so a turned page works too. Measured from the page's frame, not with `currentDestination` and
  /// `go(to: PDFDestination)`: those two did not give back the same place.
  func place() -> (page: Int, y: Double, scale: Double)? {
    let top = pdfView.safeAreaInsets.top
    guard let doc = pdfView.document, let page = pdfView.page(for: CGPoint(x: pdfView.bounds.midX, y: top), nearest: true)
    else { return nil }
    let frame = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
    let fit = abs(pdfView.scaleFactor - pdfView.scaleFactorForSizeToFit) < 0.01
    if onePage, fit { return (doc.index(for: pdfView.currentPage ?? page), 0, 0) }   // all of it is in the middle of the view
    return (doc.index(for: page), Double((top - frame.minY) / pdfView.scaleFactor), fit ? 0 : Double(pdfView.scaleFactor))
  }

  func savePlace() {
    guard let id = current?.id, let p = place() else { return }
    recents.update(id) { $0.page = p.page; $0.y = p.y; $0.scale = p.scale }
  }

  /// A page past the end (a reading list's, written by hand) shows the last one. The scale first: changing it moves the page. Fit (0) keeps `autoScales`, so a rotation still fits the width.
  func restore(_ r: Recent) {
    guard let doc = pdfView.document, let page = doc.page(at: max(0, min(r.page, doc.pageCount - 1))), let sv = scrollPan?.view as? UIScrollView else { return }
    view.layoutIfNeeded()
    if r.scale > 0 { pdfView.scaleFactor = CGFloat(r.scale) } else { pdfView.autoScales = true }
    pdfView.go(to: page)
    pdfView.layoutIfNeeded()
    if onePage, r.scale == 0 { return }   // the whole page, in the middle
    let frame = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
    sv.contentOffset.y += frame.minY + CGFloat(r.y) * pdfView.scaleFactor - pdfView.safeAreaInsets.top
    if onePage {   // nothing above or below to scroll into
      let i = sv.adjustedContentInset
      sv.contentOffset.y = max(-i.top, min(sv.contentOffset.y, sv.contentSize.height + i.bottom - sv.bounds.height))
    }
  }

  // MARK: the page's number, and bookmarks

  /// "3 / 48" in the page's corner, the page in the middle of the view; filled in while that page has a bookmark. Its menu sets one and
  /// lists them all.
  private(set) lazy var pageButton: UIButton = {
    var c = UIButton.Configuration.gray()
    c.buttonSize = .small
    c.cornerStyle = .capsule
    c.imagePadding = 5
    c.baseForegroundColor = .secondaryLabel
    c.background.visualEffect = UIBlurEffect(style: .systemThinMaterial)
    c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium); return a }
    let b = UIButton(configuration: c)
    b.accessibilityIdentifier = "pageNumber"
    b.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.pageMenu() ?? []) }])
    b.showsMenuAsPrimaryAction = true
    b.isHidden = true
    return b
  }()
  private lazy var pageLow = pageButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
  var bookmarks: [Bookmark] = [] { didSet { showPageNumber() } }

  private func showPageNumber() {
    guard current != nil, let doc = pdfView.document, let i = middlePage else { return pageButton.isHidden = true }
    let marked = bookmarks.contains { $0.page == i }, title = "\(i + 1) / \(doc.pageCount)", label = "Page \(i + 1) of \(doc.pageCount)\(marked ? ", bookmarked" : "")"
    pageButton.isHidden = false
    guard pageButton.accessibilityLabel != label else { return }   // only at a change: a new layout closes the menu of a selection
    pageButton.accessibilityLabel = label
    pageButton.configuration?.title = title
    pageButton.configuration?.image = UIImage(systemName: marked ? "bookmark.fill" : "bookmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11))
    pageButton.configuration?.imageColorTransformer = marked ? UIConfigurationColorTransformer { _ in .systemRed } : nil
  }

  private func pageMenu() -> [UIMenuElement] {
    guard let doc = pdfView.document, let i = middlePage else { return [] }
    let marked = bookmarks.contains { $0.page == i }
    let here = UIAction(title: marked ? "Remove Bookmark from Page \(i + 1)" : "Bookmark Page \(i + 1)",
                        image: UIImage(systemName: marked ? "bookmark.slash" : "bookmark")) { [weak self] _ in self?.toggleBookmark(i) }
    let all = Set(bookmarks.map(\.page)).filter { $0 < doc.pageCount }.sorted().map { p in
      let line = doc.page(at: p)?.string?.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.contains(where: \.isLetter) }
      return UIAction(title: "Page \(p + 1)", subtitle: line.map { String($0.prefix(60)) }, image: UIImage(systemName: "bookmark.fill"), state: p == i ? .on : .off) { [weak self] _ in
        self?.turn(to: p)
      }
    }
    return [here, UIMenu(title: all.isEmpty ? "" : "Bookmarks", options: .displayInline, children: all)]
  }

  private func toggleBookmark(_ page: Int) {
    guard let pdf = current?.id else { return }
    let old = bookmarks.filter { $0.page == page }   // two, if both devices set one
    do {
      if old.isEmpty { try annotations.save(Bookmark(page: page), pdf) } else { for b in old { try annotations.delete(b, pdf) } }
    } catch { say("The bookmark was not saved: \(error.localizedDescription)") }
    bookmarks = annotations.load(pdf).bookmarks
  }

  /// To the top of a page; Return leads back.
  private func turn(to page: Int) {
    guard var r = current, let from = back ?? place() else { return }
    (r.page, r.y, r.scale) = (page, 0, from.scale)
    restore(r)
    offerReturn(to: from)
  }

  // MARK: zoom by key (the View menu's), for a mouse, which cannot pinch

  @objc func zoomIn() { zoom(to: pdfView.scaleFactor * 1.25) }
  @objc func zoomOut() { zoom(to: pdfView.scaleFactor / 1.25) }
  @objc func zoomToFit() { zoom(to: 0) }

  /// 0 fits the width. What is at the top of the view stays there.
  private func zoom(to scale: CGFloat) {
    guard var r = current, let p = place() else { return }
    (r.page, r.y) = (p.page, p.y)
    r.scale = scale == 0 ? 0 : Double(min(pdfView.maxScaleFactor, max(pdfView.minScaleFactor, scale)))
    restore(r)
  }

  /// Where the person was before `jump`, while the Return button shows.
  private var back: (page: Int, y: Double, scale: Double)?
  private var backGoes: DispatchWorkItem?
  private(set) lazy var returnButton: UIButton = {
    var c = UIButton.Configuration.filled()
    c.title = "Return"
    c.image = UIImage(systemName: "arrow.uturn.backward")
    c.imagePadding = 6
    c.cornerStyle = .capsule
    let b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in
      guard let self else { return }
      if let b = back, var r = current { (r.page, r.y, r.scale) = b; restore(r) }
      forgetBack()
    })
    b.isHidden = true
    return b
  }()

  private func forgetBack() {
    backGoes?.cancel()
    back = nil
    returnButton.isHidden = true
  }

  /// Brings a part of a page (in the page's fractions) to the middle of the view. For half a minute a Return button leads back to where the
  /// person was, also after a second jump.
  func jump(to i: Int, _ part: CGRect) {
    guard let page = pdfView.document?.page(at: i), let sv = scrollPan?.view as? UIScrollView, let from = back ?? place() else { return }
    pdfView.go(to: page)
    pdfView.layoutIfNeeded()
    let f = shownFrame(page), inset = sv.adjustedContentInset
    func kept(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(v, high)) }
    sv.contentOffset = CGPoint(
      x: kept(sv.contentOffset.x + f.minX + part.midX * f.width - pdfView.bounds.midX, -inset.left, max(-inset.left, sv.contentSize.width + inset.right - sv.bounds.width)),
      y: kept(sv.contentOffset.y + f.minY + part.midY * f.height - pdfView.bounds.midY, -inset.top, max(-inset.top, sv.contentSize.height + inset.bottom - sv.bounds.height)))
    offerReturn(to: from)
  }

  private func offerReturn(to from: (page: Int, y: Double, scale: Double)) {
    forgetBack()
    back = from
    returnButton.isHidden = false
    let w = DispatchWorkItem { [weak self] in self?.forgetBack() }
    backGoes = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: w)
  }

  // MARK: Ask Claude in the selection's menu

  override func buildMenu(with builder: UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard builder.system == .context else { return }
    builder.insertChild(UIMenu(options: .displayInline, children: [
      UICommand(title: "Ask Claude", image: UIImage(systemName: "sparkles"), action: #selector(askSelection)),
      UICommand(title: "Highlight", image: UIImage(systemName: "highlighter"), action: #selector(highlightSelection)),
      UICommand(title: "Strikethrough", image: UIImage(systemName: "strikethrough"), action: #selector(strikeSelection)),
    ]), atStartOfMenu: .root)
  }

  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    if [#selector(zoomIn), #selector(zoomOut), #selector(zoomToFit), #selector(scrollPages), #selector(singlePage)].contains(action) { return pdfView.document != nil }
    if [#selector(askSelection), #selector(highlightSelection), #selector(strikeSelection), #selector(copy(_:))].contains(action) {
      return !(pdfView.currentSelection?.string ?? "").isEmpty
    }
    return super.canPerformAction(action, withSender: sender)
  }

  override func validate(_ command: UICommand) {
    super.validate(command)
    if command.action == #selector(scrollPages) { command.state = onePage ? .off : .on }
    if command.action == #selector(singlePage) { command.state = onePage ? .on : .off }
  }

  @objc func askSelection() {
    guard let sel = pdfView.currentSelection, let page = sel.pages.first else { return }
    if live != nil { return liveMarks.ask(sel) }
    ask(page, pdfView.convert(sel.bounds(for: page), from: page), text: sel.string ?? "")
  }

  // MARK: highlights

  @objc func highlightSelection() {
    if let sel = pdfView.currentSelection { highlight(sel, color: highlightColor) }
  }

  @objc func strikeSelection() {
    if let sel = pdfView.currentSelection { highlight(sel, color: inkColor, strike: true) }
  }

  /// One highlight per page the selection touches, one rect per line, in fractions of the page as shown (as `ask`).
  func highlight(_ sel: PDFSelection, color: String, strike: Bool = false) {
    guard let doc = pdfView.document else { return }
    let lines = sel.selectionsByLine()
    var made: [Highlight] = []
    for page in sel.pages {
      let pr = shownFrame(page)
      let rects = lines.filter { $0.pages.contains(page) }.compactMap { line -> MarkRect? in
        let c = pdfView.convert(line.bounds(for: page), from: page).intersection(pr)
        guard !c.isNull, c.width > 0, c.height > 0 else { return nil }
        return MarkRect(x: (c.minX - pr.minX) / pr.width, y: (c.minY - pr.minY) / pr.height, w: c.width / pr.width, h: c.height / pr.height)
      }
      if !rects.isEmpty { made.append(Highlight(page: doc.index(for: page), color: color, rects: rects, strike: strike ? true : nil)) }
    }
    changeHighlights(add: made, name: strike ? "Strikethrough" : "Highlight")
    pdfView.clearSelection()
  }

  /// Every change to highlights goes through here, so each can be undone (and redone) as one step, with the ink's
  /// strokes in the same list.
  func changeHighlights(add: [Highlight] = [], remove: [Highlight] = [], name: String) {
    guard let pdf = current?.id, !(add.isEmpty && remove.isEmpty) else { return }
    let before = Dictionary(marks.highlights.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let now = Date()
    // a later stamp than any copy before, so a highlight brought back wins over its own tombstone everywhere
    let added = add.map { h -> Highlight in
      var h = h
      h.updatedAt = max(now, h.updatedAt.addingTimeInterval(0.002))
      h.deleted = nil
      return h
    }
    for h in remove { try? annotations.delete(h, pdf) }
    for h in added { try? annotations.save(h, pdf) }
    marks.highlights = annotations.load(pdf).highlights
    let struck = Set((add + remove).filter { $0.strike == true }.map(\.page))
    for p in struck { editor?.wrote(p); call?.wrote(p) }
    if !struck.isEmpty { editor?.moved() }
    // the step back: what was removed or replaced comes back, what is new goes
    let back = remove + added.compactMap { before[$0.id] }, drop = added.filter { before[$0.id] == nil }
    undo.registerUndo(withTarget: self) { [pdf] r in
      guard r.current?.id == pdf else { return }
      r.changeHighlights(add: back, remove: drop, name: name)
    }
    undo.setActionName(name)
  }

  /// The same for typed texts.
  func changeTexts(add: [TextBox] = [], remove: [TextBox] = [], name: String) {
    guard let pdf = current?.id, !(add.isEmpty && remove.isEmpty) else { return }
    let before = Dictionary(marks.texts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let added = add.map { t -> TextBox in
      var t = t
      t.updatedAt = max(Date(), t.updatedAt.addingTimeInterval(0.002))
      t.deleted = nil
      return t
    }
    for t in remove { try? annotations.delete(t, pdf) }
    for t in added { try? annotations.save(t, pdf) }
    marks.texts = annotations.load(pdf).texts
    for p in Set((add + remove).flatMap { [$0.page, before[$0.id]?.page ?? $0.page] }) { editor?.wrote(p) }
    editor?.moved()
    if let t = add.last ?? remove.last { call?.wrote(t.page) }
    let back = remove + added.compactMap { before[$0.id] }, drop = added.filter { before[$0.id] == nil }
    undo.registerUndo(withTarget: self) { [pdf] r in
      guard r.current?.id == pdf else { return }
      r.changeTexts(add: back, remove: drop, name: name)
    }
    undo.setActionName(name)
  }

  /// One list of steps for this PDF's annotations: highlights, texts, recolours, deletions and the ink (`PageMarks.step`). The bar's Undo button (Redo on a long press) uses it,
  /// and so does the system's own Undo wherever it reaches the reader. Emptied when another PDF is shown.
  let undo = UndoManager()
  override var undoManager: UndoManager? { undo }

  lazy var undoItem: UIBarButtonItem = {
    let i = UIBarButtonItem(title: "Undo", image: UIImage(systemName: "arrow.uturn.backward"), primaryAction: UIAction { [weak self] _ in
      self?.undo.undo()
    }, menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
      guard let self else { return done([]) }
      let redo = UIAction(title: undo.canRedo ? "Redo \(undo.redoActionName)" : "Redo", image: UIImage(systemName: "arrow.uturn.forward"),
                          attributes: undo.canRedo ? [] : .disabled) { [weak self] _ in self?.undo.redo() }
      done([redo])
    }]))
    i.isEnabled = false
    for n in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
              .NSUndoManagerCheckpoint] {
      NotificationCenter.default.addObserver(forName: n, object: undo, queue: .main) { [weak self] _ in self?.undoChanged() }
    }
    return i
  }()

  func undoChanged() { undoItem.isEnabled = undo.canUndo || undo.canRedo }

  /// The text between where the drag began and where it is now is selected as it moves, and highlighted or struck out when it ends.
  /// Under 8 points is a slip.
  @objc func dragHighlight(_ g: BoxPan) {
    let p = g.location(in: pdfView), s = g.start
    guard let doc = pdfView.document, let a = pdfView.page(for: s, nearest: true), let b = pdfView.page(for: p, nearest: true)
    else { return }
    let sel = doc.selection(from: a, at: pdfView.convert(s, to: a), to: b, at: pdfView.convert(p, to: b))
    switch g.state {
    case .began, .changed: pdfView.setCurrentSelection(sel, animate: false)
    case .ended:
      if hypot(p.x - s.x, p.y - s.y) >= 8, let sel, !(sel.string ?? "").isEmpty { highlight(sel, color: color, strike: tool == .strike) }
      else { pdfView.clearSelection() }
    default: pdfView.clearSelection()
    }
  }

  /// An arrow, a line or a circle in a paper: one stroke of the pen, in its colour and width, so that saving, Undo, the
  /// Eraser and the other device treat it as writing. `a` and `b` are in the PDF view's points.
  func drawShape(_ s: LiveShape, from a: CGPoint, to b: CGPoint) {
    guard let doc = pdfView.document, let page = pdfView.page(for: a, nearest: true) else { return }
    let f = shownFrame(page), k = pdfView.scaleFactor   // ink is in the page's own points
    let ends = [a, b].map { liveMarks.fraction($0, page) }.map { CGPoint(x: $0.x * f.width / k, y: $0.y * f.height / k) }
    let points = penPath(s, from: ends[0], to: ends[1], head: inkHead).enumerated().map { i, p in
      PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: shapeWidth, height: shapeWidth), opacity: 1, force: 1,
                    azimuth: 0, altitude: .pi / 2)
    }
    marks.add(PKStroke(ink: PKInk(.pen, color: Self.uiColor(color, ink: true)), path: PKStrokePath(controlPoints: points, creationDate: Date())),
              page: doc.index(for: page))
  }
  var inkHead: CGFloat { 8 + inkWidth * 2.4 }
  /// PencilKit's pen of width 2.5 makes points 3.16 wide (measured): a shape's line is as thick as the pen's.
  var shapeWidth: CGFloat { inkWidth * 1.27 }

  @objc func pointLaser(_ g: BoxPan) {
    if g.state == .began { laser.move(to: pdfView.convert(g.start, to: view)) }
    if g.state == .began || g.state == .changed { laser.move(to: g.location(in: view)) } else { laser.lift() }
  }

  /// The Eraser's drag deletes every highlight and text it passes over: the whole path from the last point to this one is
  /// checked (a quick stroke skips over a thin line between two samples), with a few points of slack.
  var eraseFrom: CGPoint?
  @objc func eraseHighlights(_ g: BoxPan) {
    guard tool == .eraser else { return }
    let p = g.location(in: pdfView)
    if g.state == .began { eraseFrom = g.start }
    defer { eraseFrom = g.state == .began || g.state == .changed ? p : nil }
    let a = eraseFrom ?? p
    func crossed(_ v: UIView) -> Bool {
      let r = v.convert(v.bounds, to: pdfView).insetBy(dx: -3, dy: -3)
      return (0...8).contains { i in
        let t = CGFloat(i) / 8
        return r.contains(CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t))
      }
    }
    changeTexts(remove: marks.shownTexts.filter(crossed).map(\.box), name: "Erase Text")
    let hit = Set(marks.shownShades.filter(crossed).map(\.highlight.id))
    let gone = marks.highlights.filter { hit.contains($0.id) }
    guard let h = gone.first else { return }
    changeHighlights(remove: gone, name: "Erase \(Self.noun(h))")
  }

  private static func noun(_ h: Highlight) -> String { h.strike == true ? "Strikethrough" : "Highlight" }

  /// A tapped highlight or strikethrough: another colour, or Delete.
  func editHighlight(_ h: Highlight, from v: UIView) {
    guard presentedViewController == nil else { return }
    let a = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
    for c in Self.colors where c != h.color {
      a.addAction(UIAlertAction(title: c.capitalized, style: .default) { [self] _ in
        var n = h
        n.color = c
        changeHighlights(add: [n], name: "\(Self.noun(h)) Colour")
      })
    }
    a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [self] _ in
      changeHighlights(remove: [h], name: "Delete \(Self.noun(h))")
    })
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    a.popoverPresentationController?.sourceView = v
    a.popoverPresentationController?.sourceRect = v.bounds
    present(a, animated: true)
  }

  // MARK: a box, by Pencil or (in Box mode) by finger

  /// A pan that remembers where the touch landed: a pan begins only after some movement, and its translation then
  /// counts from there, so the box would lose its first 10 points or so.
  final class BoxPan: UIPanGestureRecognizer {
    var start = CGPoint.zero
    /// PDFKit's own text selection waits until this pan fails, but not its scrolling and zooming. Without it, a mouse
    /// drag on the Mac selected text even in Box mode. Not for the Pencil: holding it still still selects text.
    var wins = false
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
      // not the line guide's own drag, which waits for every recognizer of the PDF view (both would wait for good)
      guard wins, !(other is LineGuide.Drag), let v = other.view, v.isDescendant(of: view!), !(v is UIScrollView) else { return false }
      // nor the ink canvas's own drawing: PencilKit keeps its recognizer on a view inside the canvas. Made to wait, it drew
      // the stroke and took it away again as soon as this pan began, so on the Mac the Pen left nothing
      return !sequence(first: v, next: \.superview).contains { $0 is PKCanvasView }
    }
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
      if !Self.mac { boxMode = false }
      ask(page, r, text: page.selection(for: pdfView.convert(r, to: page))?.string ?? "")
    default:
      boxView.isHidden = true
    }
  }

  /// `r` is in the PDF view's points; the question keeps it as fractions of the page as shown.
  func ask(_ page: PDFPage, _ r: CGRect, text: String) {
    guard let doc = pdfView.document else { return }
    let pr = shownFrame(page)
    let c = r.intersection(pr)
    guard !c.isNull else { return }
    let rect = MarkRect(x: (c.minX - pr.minX) / pr.width, y: (c.minY - pr.minY) / pr.height,
                        w: c.width / pr.width, h: c.height / pr.height)
    openChat(Question(page: doc.index(for: page), rect: rect, text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
  }

  /// An Ask box without a drag, around `p`: half as wide as its page and a tenth as high, and wholly on it. On a live deck a note.
  func ask(at p: CGPoint) {
    if live != nil { return liveMarks.note(at: p) }
    guard let page = pdfView.page(for: p, nearest: true) else { return }
    let f = shownFrame(page), w = f.width / 2, h = f.height / 10
    let r = CGRect(x: max(f.minX, min(p.x - w / 2, f.maxX - w)), y: max(f.minY, min(p.y - h / 2, f.maxY - h)), width: w, height: h)
    ask(page, r, text: page.selection(for: pdfView.convert(r, to: page))?.string ?? "")
  }

  /// The relay (a Messages API endpoint on the Claude subscription), from `MARGIN_RELAY` in Local.xcconfig.
  static var relay = (Bundle.main.object(forInfoDictionaryKey: "MarginRelay") as? String).flatMap { URL(string: $0) }
    .flatMap { $0.host == nil ? nil : $0 }

  // MARK: the chat panel

  let panel = ChatPanel()
  var chat: Question? { didSet { if chat?.id != oldValue?.id { dictation.leave() } } }   // the question in the panel; saved at its first ask
  var talk: String? { didSet { if talk != oldValue { dictation.leave() } } }             // or the edit in it (`EditTalk.id`)
  var run: Run?                    // the answer being written: one at a time
  lazy var pdfRight = pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor)

  static var session = URLSession.shared   // the UI tests' `-stub` swaps it

  /// Questions and their chats, one file each, in the app's own folder and, once picked in the library's menu, in a
  /// shared one (the same iCloud Drive folder on each device).
  lazy var store = ChatStore(local: Self.chatsFolder, shared: shared)
  /// Highlights and handwriting, beside the questions (`Annotations/<pdfID>/`) and shared the same way.
  lazy var annotations = AnnotationStore(local: Self.chatsFolder, shared: shared)
  static var chatsFolder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chats")
  }

  /// The picked folder, kept as `bookmarkData()` (checked on the iPad to survive restarts and reinstalls). Its
  /// security-scoped access stays open while the app runs. nil: none picked, or it can't be reached.
  lazy var shared: URL? = {
    guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
          url.startAccessingSecurityScopedResource() else { return nil }
    if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey) }
    return url
  }()
  static let bookmarkKey = "chatsFolderBookmark"

  /// A folder just picked: kept, and used from now on. The open PDF's questions are merged with it at once.
  func share(_ url: URL) throws {
    guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
    do { UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmarkKey) } catch {
      url.stopAccessingSecurityScopedResource()
      throw error
    }
    shared?.stopAccessingSecurityScopedResource()
    shared = url
    store = ChatStore(local: Self.chatsFolder, shared: url)
    annotations = AnnotationStore(local: Self.chatsFolder, shared: url)
    recents.mirror = url
    recents.sync()
    mirrorAll()
    reloadAnnotations()
  }

  /// The open PDF's questions and annotations, read again: after a folder is picked, and back from the background,
  /// where the other device may have changed them (a stroke here would otherwise save a stale page over its ink).
  func reloadAnnotations() {
    if let id = current?.id {
      marks.flush()
      marks.questions = store.load(id)
      let a = annotations.load(id)
      marks.highlights = a.highlights
      marks.texts = a.texts
      bookmarks = a.bookmarks
      editor?.reloadTalks()
      let ink = a.ink.mapValues(\.data)
      if ink != marks.ink { undo.removeAllActions(); undoChanged() }   // the other device wrote: a step back would take that away
      marks.ink = ink
      fetchMarks(id)
    }
  }

  // MARK: the column

  /// On the right: a chat, with this PDF's open chats as tabs above it, and under it the list of all its questions. It slides in
  /// from the right edge with a swipe (the left edge stays iOS's way back to the library) and out with a swipe to the right, a tap on
  /// the page or the chat button. It sits beside the page, which narrows once the column is in; in compact width it covers the
  /// page. Its width is the person's: the grip on its left edge drags it wider or narrower (280 points, or 25% of a narrow window, to
  /// 75%, kept for next time); dragged narrower still it closes; dragged past 85%, or a double tap on the grip, or the chat's ⤢
  /// button, and it covers the whole window ("full"), until dragged or tapped back.
  let column = UIView()
  let grip = Grip()
  lazy var gripPan = UIPanGestureRecognizer(target: self, action: #selector(dragGrip))
  var gripStart: CGFloat = 0
  var columnShare: CGFloat {
    get { CGFloat(UserDefaults.standard.object(forKey: "columnShare") as? Double ?? 0.38) }
    set { UserDefaults.standard.set(Double(min(0.75, max(0.1, newValue))), forKey: "columnShare") }
  }
  var columnFull: Bool {
    get { UserDefaults.standard.bool(forKey: "columnFull") }
    set { UserDefaults.standard.set(newValue, forKey: "columnFull") }
  }
  var columnOpen = false
  var dragging = false
  lazy var columnX = column.leadingAnchor.constraint(equalTo: view.trailingAnchor)   // 0 closed, -width open
  lazy var columnW = column.widthAnchor.constraint(equalToConstant: 300)
  lazy var click = UITapGestureRecognizer(target: self, action: #selector(closeColumn))
  lazy var barsTap = UITapGestureRecognizer(target: self, action: #selector(tapBars))
  lazy var edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(dragColumn))
  lazy var columnPan = UIPanGestureRecognizer(target: self, action: #selector(dragColumn))

  func setUpColumn() {
    column.isHidden = true
    column.backgroundColor = ChatPanel.ground
    for v in [pdfView, column] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
    addChild(panel)
    let line = UIView()   // the column's edge against the page
    line.backgroundColor = .separator
    for v in [sidebar, panel.view!, line] { v.translatesAutoresizingMaskIntoConstraints = false; column.addSubview(v) }
    panel.didMove(toParent: self)
    panel.view.isHidden = true
    NSLayoutConstraint.activate([
      pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor), pdfRight,
      pdfView.topAnchor.constraint(equalTo: view.topAnchor), pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      columnX, columnW, column.topAnchor.constraint(equalTo: view.topAnchor), column.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      sidebar.leadingAnchor.constraint(equalTo: column.leadingAnchor), sidebar.trailingAnchor.constraint(equalTo: column.trailingAnchor),
      sidebar.topAnchor.constraint(equalTo: column.topAnchor), sidebar.bottomAnchor.constraint(equalTo: column.bottomAnchor),
      panel.view.leadingAnchor.constraint(equalTo: column.leadingAnchor), panel.view.trailingAnchor.constraint(equalTo: column.trailingAnchor),
      panel.view.topAnchor.constraint(equalTo: column.safeAreaLayoutGuide.topAnchor),
      panel.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),   // else the web view scrolls the chat out of sight
      line.leadingAnchor.constraint(equalTo: column.leadingAnchor), line.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
      line.topAnchor.constraint(equalTo: column.topAnchor), line.bottomAnchor.constraint(equalTo: column.bottomAnchor),
    ])
    view.keyboardLayoutGuide.usesBottomSafeArea = false   // no keyboard: down to the edge
    edgePan.edges = .right
    for g in [edgePan, columnPan] { g.delegate = self }
    view.addGestureRecognizer(edgePan)
    column.addGestureRecognizer(columnPan)

    grip.accessibilityIdentifier = "grip"
    grip.accessibilityLabel = "Column width"
    grip.isHidden = true
    grip.translatesAutoresizingMaskIntoConstraints = false
    view.insertSubview(grip, aboveSubview: column)
    NSLayoutConstraint.activate([
      grip.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: -Grip.out), grip.widthAnchor.constraint(equalToConstant: 24),
      grip.topAnchor.constraint(equalTo: column.safeAreaLayoutGuide.topAnchor), grip.bottomAnchor.constraint(equalTo: column.bottomAnchor),
    ])
    gripPan.delegate = self
    grip.addGestureRecognizer(gripPan)
    let full = UITapGestureRecognizer(target: self, action: #selector(toggleFull))
    full.numberOfTapsRequired = 2
    grip.addGestureRecognizer(full)
    registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: Self, _) in
      self.showBarItems()
      self.keepingPlace { self.fit(self.view.bounds.size) }
    }
  }

  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .right }

  /// Opens or closes the column. Opening slides it in over the page, then the page narrows; closing widens the page
  /// under it first, then slides it out. Closing also closes the question in it. The page keeps its place.
  func setColumn(_ open: Bool, animated: Bool = true, then: @escaping () -> Void = {}) {
    columnOpen = open
    sizeColumn(view.bounds.size)
    if !open { talk = nil; if chat != nil { chat = nil; marks.openID = nil } }
    if !open { takeKeys() }
    if open { sidebar.reload() }
    column.isHidden = false
    if !open { keepingPlace { pdfRight.constant = 0 } }
    view.layoutIfNeeded()
    UIView.animate(withDuration: animated ? 0.3 : 0, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
      self.columnX.constant = open ? -self.columnW.constant : 0
      self.view.layoutIfNeeded()
    } completion: { _ in
      guard self.columnOpen == open, !self.dragging else { return }
      defer { then() }
      if open { self.keepingPlace { self.fit(self.view.bounds.size) } }
      else { self.column.isHidden = true; self.panel.view.isHidden = true }
    }
  }

  @objc func closeColumn() { if dictation.stop() { return }; if liveMarks.closeBubble() { return }; if columnOpen { setColumn(false) } }

  /// The column follows the finger: in from the right edge, or out to the right. Let go past halfway, or with a flick,
  /// and it finishes the move; otherwise it goes back.
  @objc func dragColumn(_ g: UIPanGestureRecognizer) {
    let w = columnW.constant, opening = g === edgePan
    switch g.state {
    case .began:
      dragging = true
      sizeColumn(view.bounds.size)
      column.isHidden = false
      if opening { sidebar.reload(); fillColumn() }
      holdPlace()
    case .changed:
      columnX.constant = min(0, max(-w, (opening ? 0 : -w) + g.translation(in: view).x))
      if traitCollection.horizontalSizeClass != .compact, !columnFull { pageFollows() }
    default:
      dragging = false
      let v = g.velocity(in: view).x
      let open = g.state != .ended ? !opening : abs(v) > 300 ? v < 0 : columnX.constant < -w / 2
      setColumn(open)
    }
  }

  /// The column's width: the person's share of the window, all of it in compact width or when full. Where it sits
  /// beside the page, the page ends at its left edge.
  func fit(_ size: CGSize) {
    let over = sizeColumn(size)
    guard !dragging else { return }
    columnX.constant = columnOpen ? -columnW.constant : 0
    pdfRight.constant = columnOpen && !over ? -columnW.constant : 0
  }

  /// Sets the column's width; true when it covers the page (compact width, or full).
  @discardableResult func sizeColumn(_ size: CGSize) -> Bool {
    let compact = traitCollection.horizontalSizeClass == .compact
    grip.isHidden = compact || !columnOpen
    let over = compact || columnFull
    columnW.constant = over ? size.width : max(leastColumn(size), size.width * columnShare).rounded()
    return over
  }
  private func leastColumn(_ size: CGSize) -> CGFloat { min(280, size.width * 0.25) }

  #if DEBUG
  var worstGap: CGFloat = -1   // no drag yet
  #endif
  /// The page ends at the column's edge while a drag moves it, down to a quarter of the window; past that the column goes over it.
  private func pageFollows() {
    pdfRight.constant = max(columnX.constant, -0.75 * view.bounds.width)
    putPlace()
    #if DEBUG
    if let page = pdfView.currentPage { worstGap = max(worstGap, abs(shownFrame(page).midX - max(column.frame.minX, view.bounds.width / 4) / 2).rounded()) }
    #endif
  }

  /// The grip follows the finger (or the pointer), and the page follows the grip.
  @objc func dragGrip(_ g: UIPanGestureRecognizer) {
    let size = view.bounds.size
    switch g.state {
    case .began:
      dragging = true
      grip.held = true
      gripStart = columnW.constant
      holdPlace()
    case .changed:
      let w = min(size.width, max(leastColumn(size), gripStart - g.translation(in: view).x))
      columnW.constant = w
      columnX.constant = -w
      pageFollows()
    default:
      dragging = false
      grip.held = false
      if g.state == .ended, gripStart - g.translation(in: view).x < leastColumn(size) / 2 { return setColumn(false) }
      let share = columnW.constant / size.width
      columnFull = share > 0.85
      if !columnFull { columnShare = share }
      keepingPlace { fit(size) }
    }
  }

  @objc func toggleFull() {
    columnFull.toggle()
    keepingPlace { fit(view.bounds.size) }
  }

  override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
    super.viewWillTransition(to: size, with: coordinator)
    coordinator.animate(alongsideTransition: { [weak self] _ in self?.fit(size) }) { [weak self] _ in self?.editor?.moved() }
  }

  /// Opens a question (new, or asked before) in the column, over the list.
  func openChat(_ q: Question) {
    let was = chat != nil || talk != nil, new = q.turns.isEmpty
    put(q)
    if was { readyToType(new: new) } else { slideIn { [weak self] in self?.readyToType(new: new) } }
  }

  /// The chat's ask box gets the keys without a tap. A question asked before is opened to be read, so there only with a keyboard
  /// attached: the one on the screen would cover it. Not at once: dictation opens the chat too, and then keeps the keys itself.
  private func readyToType(new: Bool = false) {
    DispatchQueue.main.async { [self] in
      guard chat != nil || talk != nil, new || Self.mac || GCKeyboard.coalesced != nil, !dictation.on, call == nil, presentedViewController == nil
      else { return }
      panel.takeKeys()
    }
  }

  /// Opens an edit and what was said about it (`Editor.talks`) in the same place, at its page (`go`: false where the person just
  /// drew its box there).
  func openTalk(_ id: String, go: Bool = true) {
    guard let t = editor?.talks.first(where: { $0.id == id }) else { return }
    let was = chat != nil || talk != nil
    put(t)
    if go, let page = pdfView.document?.page(at: t.page), middlePage != t.page { pdfView.go(to: page) }
    if was { readyToType() } else { slideIn { [weak self] in self?.readyToType() } }
  }

  private func put(_ q: Question) {
    talk = nil
    chat = q
    marks.draft = q.turns.isEmpty ? q : nil
    marks.openID = q.id
    front(q.id)
    showChat()
  }

  private func put(_ t: EditTalk) {
    chat = nil
    if marks.openID != nil { marks.openID = nil }
    talk = t.id
    front(t.id)
    showTalk()
  }

  /// The chats open as tabs above the chat, for each PDF; kept, so that they are there at the next launch. One that was deleted
  /// since is left out where they are read (`isChat`).
  private var tabs: [String] {
    get { current.flatMap { (UserDefaults.standard.dictionary(forKey: "tabs") as? [String: [String]])?[$0.id] } ?? [] }
    set {
      guard let id = current?.id else { return }
      var all = UserDefaults.standard.dictionary(forKey: "tabs") as? [String: [String]] ?? [:]
      all[id] = newValue.isEmpty ? nil : newValue
      UserDefaults.standard.set(all, forKey: "tabs")
    }
  }
  private var lastFront: [String: String] = [:]   // by PDF: the tab last in front

  private func isChat(_ id: String) -> Bool { marks.questions.contains { $0.id == id } || editor?.talks.contains { $0.id == id } == true }

  private func front(_ id: String) {
    if let pdf = current?.id { lastFront[pdf] = id }
    let all = tabs.filter { $0 == id || isChat($0) }
    tabs = all.contains(id) ? all : all.suffix(11) + [id]
  }

  /// Another chat of this document, from a tab or a list.
  func open(_ id: String, go: Bool = true) {
    guard let q = marks.questions.first(where: { $0.id == id }) else { return openTalk(id, go: go) }
    if go { sidebar.onPick(q) } else { openChat(q) }
  }

  /// Closes a tab; the one beside it comes to the front, and with the last one the column closes. The chat itself stays in the lists.
  private func shut(_ id: String) {
    let i = tabs.firstIndex(of: id) ?? 0
    tabs = tabs.filter { $0 != id && isChat($0) }
    guard id == chat?.id ?? talk else { return showOpen() }
    if let pdf = current?.id { lastFront[pdf] = nil }
    if tabs.isEmpty { setColumn(false) } else { open(tabs[min(i, tabs.count - 1)], go: false) }
  }

  /// A chat about the whole page in view.
  private func newChat() -> Question? {
    guard let i = middlePage, let page = pdfView.document?.page(at: i) else { return nil }
    return Question(page: i, rect: .page, text: page.string ?? "")
  }

  /// What the chat button and the swipe from the edge bring: the call's chat, else the tab last in front, else the newest chat, else a
  /// new one. The page stays where it is. A live deck's session answers for itself, so there it is the list, as it is without a relay.
  private func fillColumn() {
    guard live == nil, let pdf = current?.id else { return }
    let ids = [call?.chatID, lastFront[pdf]].compactMap { $0 } + past.map(\.id)
    if let id = ids.first(where: isChat) {
      if let q = marks.questions.first(where: { $0.id == id }) { put(q) } else if let t = editor?.talks.first(where: { $0.id == id }) { put(t) }
    } else if Self.relay != nil, let q = newChat() { put(q) } else { return }
    panel.view.transform = .identity
    panel.view.isHidden = false
  }

  /// The open chat again, whichever kind it is.
  private func showOpen() { if chat != nil { showChat() } else { showTalk() } }

  /// `then`: once it stands still. A web view that gets the keys while it is still off the screen scrolls to its box, and stays shifted.
  private func slideIn(then: @escaping () -> Void) {
    panel.view.isHidden = false
    if columnOpen {   // slides in over the list
      panel.view.transform = CGAffineTransform(translationX: columnW.constant, y: 0)
      UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) { self.panel.view.transform = .identity } completion: { _ in then() }
    } else {
      setColumn(true, then: then)
    }
  }

  /// Back to the list: the chat slides off to the right.
  func closeChat() {
    guard chat != nil || talk != nil else { return }
    takeKeys()
    chat = nil
    talk = nil
    marks.openID = nil
    sidebar.reload()
    UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
      self.panel.view.transform = CGAffineTransform(translationX: self.columnW.constant, y: 0)
    } completion: { _ in
      guard self.chat == nil, self.talk == nil else { return }
      self.panel.view.isHidden = true
      self.panel.view.transform = .identity
    }
  }

  /// The page stays where it was while the panes beside it change, and grows and shrinks with its room, as an editor's pane does: also a
  /// page zoomed past the width, which then shows the same part of itself.
  func keepingPlace(_ change: () -> Void) {
    holdPlace()
    change()
    putPlace()
  }

  /// Where the page was when a change beside it began, and how far across a page zoomed past the width was.
  private var held: (r: Recent, x: CGFloat?, width: CGFloat)?

  private func holdPlace() {
    savePlace()
    held = recents.list.first { $0.id == current?.id }.map { ($0, acrossRange == nil ? nil : (scrollPan?.view as? UIScrollView)?.contentOffset.x, max(1, pdfView.bounds.width)) }
  }

  private func putPlace() {
    view.layoutIfNeeded()
    guard var held else { return }
    let k = pdfView.bounds.width / held.width
    held.r.scale = min(Double(pdfView.maxScaleFactor), held.r.scale * Double(k))   // 0, fit, stays 0
    restore(held.r)
    if let x = held.x.map({ $0 * k }), let range = acrossRange { (scrollPan?.view as? UIScrollView)?.contentOffset.x = min(range.upperBound, max(range.lowerBound, x)) }
  }

  /// How far the page can go across; nil when it is no wider than the view.
  private var acrossRange: ClosedRange<CGFloat>? {
    guard let sv = scrollPan?.view as? UIScrollView else { return nil }
    let low = -sv.adjustedContentInset.left, high = sv.contentSize.width + sv.adjustedContentInset.right - sv.bounds.width
    return high > low + 1 ? low...high : nil
  }

  struct Show: Encodable {
    let id: String, page: Int, number: Int, whole: Bool, text: String, turns: [Turn], running: String?, canAsk: Bool, canEdit: Bool
    let list: [Past], tabs: [String], phone: Bool, model = claudeModel, mic = Ear.works
  }
  struct ShowTalk: Encodable {
    struct Turn: Encodable { let id: String, role: String, content: String, parent: String?, commit: String?, undone: Bool? }
    let id: String, page: Int, edit = true, box: Bool, turns: [Turn], running: String?, canAsk: Bool
    let list: [Past], tabs: [String], phone: Bool, mic = Ear.works
  }
  /// A chat of this document in the panel's list; `at`: when it last changed, in milliseconds.
  struct Past: Encodable { let id: String, title: String, number: Int?, page: Int, at: Double }
  struct Piece: Encodable { let id: String, text: String }
  struct Failure: Encodable { let id: String, message: String }

  /// This document's questions and edits, the newest first.
  private var past: [Past] {
    func title(_ said: String?, _ empty: String) -> String { said?.split(separator: "\n").first.map(String.init) ?? empty }
    let saved = marks.questions, new = chat.flatMap { c in saved.contains { $0.id == c.id } ? nil : c }
    let asked = (saved + [new].compactMap { $0 }).sorted(by: PageMarks.reading).enumerated().filter { $1.id != new?.id }.map { i, q in   // numbered as on the page, where a new one counts
      Past(id: q.id, title: title(q.turns.first { $0.role == "user" }?.content, defaultQuestion), number: i + 1, page: q.page,
           at: q.updatedAt.timeIntervalSince1970 * 1000)
    }
    let edits = (editor?.talks ?? []).map { e in
      Past(id: e.id, title: title(e.turns.first { $0.role == "user" }?.content, "Pen marks"), number: nil, page: e.page,
           at: e.updatedAt.timeIntervalSince1970 * 1000)
    }
    return (asked + edits).sorted { $0.at > $1.at }
  }

  /// Sends the open question to the panel. While its answer is being written, that answer is left out of the turns:
  /// the panel streams it into its own place.
  func showChat() {
    guard let q = chat else { return }
    let mine = run?.q.id == q.id ? run : nil
    let number = marks.number(q)
    panel.call("show", Show(id: q.id, page: q.page, number: number, whole: q.rect == .page, text: q.text, turns: mine?.q.turns ?? q.turns,
                            running: mine?.user.id, canAsk: run == nil && Self.relay != nil, canEdit: editor != nil,
                            list: past, tabs: tabs.filter { $0 == q.id || isChat($0) }, phone: canCall && call == nil))
    #if DEBUG
    panel.probe.text = String(format: "Page %d · x %.3f y %.3f w %.3f h %.3f\n%@",
                              q.page + 1, q.rect.x, q.rect.y, q.rect.w, q.rect.h, String(q.text.prefix(300)))
    #endif
  }

  /// Sends the open edit to the panel, as a chat in one line: each turn answers the one before.
  func showTalk() {
    guard let id = talk else { return }
    guard let editor, let t = editor.talks.first(where: { $0.id == id }) else { return closeChat() }   // deleted, here or elsewhere
    let turns = t.turns.enumerated().map { i, u in
      let said = u.sent == true ? (i > 0 ? "Sent again" : u.content.isEmpty ? "Pen marks" : "") : ""
      return ShowTalk.Turn(id: u.id, role: u.role, content: said + (said.isEmpty || u.content.isEmpty ? "" : ": ") + u.content,
                           parent: i > 0 ? t.turns[i - 1].id : nil, commit: u.undone == true ? nil : u.commit, undone: u.undone)
    }
    panel.call("show", ShowTalk(id: id, page: t.page, box: t.box != nil, turns: turns, running: t.waiting ? t.turns.last?.id : nil, canAsk: editor.canReply(t),
                                list: past, tabs: tabs.filter(isChat), phone: canCall && call == nil))
  }

  /// While an edit is open, the panel's messages are about it.
  private func handleTalk(_ id: String, _ m: [String: Any]) {
    guard let editor, let t = editor.talks.first(where: { $0.id == id }) else { return }
    switch m["type"] as? String {
    case "ask": if let text = m["question"] as? String, !text.isEmpty { editor.reply(id, text) }
    case "undo": if let c = m["commit"] as? String { editor.undo(c) }
    case "delete": editor.forget(t)
    case "close": closeChat()
    case "wide": toggleFull()
    default: break
    }
  }

  func handle(_ m: [String: Any]) {
    if ["ask", "typed", "open", "shut", "new"].contains(m["type"] as? String) { dictation.leave() }
    if m["type"] as? String == "mic" { return dictation.toggleInChat() }
    if m["type"] as? String == "ready" { return chatHasKeys ? readyToType() : () }   // not if the person went back to the page meanwhile
    if m["type"] as? String == "copy" { UIPasteboard.general.string = m["text"] as? String; return }
    if let id = m["id"] as? String {
      if m["type"] as? String == "open" { return open(id) }
      if m["type"] as? String == "shut" { return shut(id) }
    }
    switch m["type"] as? String {
    case "new": if let q = newChat() { openChat(q) }; return
    case "call": if call == nil { toggleCall() }; return
    case "hangup": call?.end(); return
    case "mute": call?.mute(); return
    case "skip": call?.skip(); return
    default: break
    }
    if let talk { return handleTalk(talk, m) }
    switch m["type"] as? String {
    case "ask" where m["edit"] as? Bool == true: change(parent: m["parent"] as? String, m["question"] as? String ?? "", quote: m["quote"] as? String)
    case "ask": askChat(parent: m["parent"] as? String, m["question"] as? String ?? "", quote: m["quote"] as? String)
    case "retry": if let id = m["id"] as? String { retry(id) }
    case "stop": call?.stop(); run?.task?.cancel()
    case "close": closeChat()
    case "wide": toggleFull()
    case "delete":
      guard let q = chat, let pdf = current?.id, run?.q.id != q.id else { return }
      try? store.delete(q, pdf)
      marks.questions = store.load(pdf)
      closeChat()
    default: break
    }
  }

  /// In edit mode: what was typed for the open box is an edit of the document, not a question. Asked from an answer, that
  /// answer and its question go along.
  func change(parent: String?, _ text: String, quote: String?) {
    guard let editor, let q = chat, !text.isEmpty else { return }
    let answer = q.turns.first { $0.id == parent }, asked = q.turns.first { $0.id == answer?.parent }
    let before = [asked, answer].compactMap { $0 }.map { EditTurn(role: $0.role, content: $0.content) }
    openTalk(editor.ask(q, (quote.map { "About “\($0)”: " } ?? "") + text, after: before), go: false)
  }

  func askChat(parent: String?, _ text: String, quote: String?) {
    guard run == nil, var q = chat else { return }
    let user = Turn(id: Question.newID(), role: "user", content: text.isEmpty ? defaultQuestion : text, parent: parent, quote: quote)
    q.turns.append(user)
    let sight = call?.sight(q.id)   // typed during its call: answered as what is said there
    start(q, user, shown: sight)
    if sight != nil, let run { call?.typed(run) }
  }

  /// Asks a question's user turn again. A partial answer is replaced under its own id, so follow-ups asked from it
  /// stay where they were.
  func retry(_ userID: String) {
    guard run == nil, var q = chat, let user = q.turns.first(where: { $0.id == userID }) else { return }
    let old = q.turns.first { $0.parent == userID && $0.role == "assistant" }
    q.turns.removeAll { $0.id == old?.id }
    start(q, user, replacing: old)
  }

  /// An answer being written. Saved with its question as it comes (the reply once it has text), marked incomplete
  /// until it ends; a kill, an error or Stop leaves it so. A retried partial answer stays until the new one has text.
  final class Run {
    var q: Question
    let user: Turn
    var reply: Turn
    let previous: Turn?
    let pdf: String
    var task: Task<Void, Never>?
    var unsaid = false   // the person went on speaking (`Call`): this turn is not kept, its words come with the next
    init(q: Question, user: Turn, previous: Turn?, pdf: String) {
      self.q = q; self.user = user; self.previous = previous; self.pdf = pdf
      reply = Turn(id: previous?.id ?? Question.newID(), role: "assistant", content: "", parent: user.id, model: claudeModel,
                   incomplete: true)
    }
    var saved: Question {
      var s = q
      s.updatedAt = Date()
      if unsaid { s.turns.removeAll { $0.id == user.id }; return s }
      if let t = reply.content.isEmpty ? previous : reply { s.turns.append(t) }
      return s
    }
  }

  /// The page with everything on it: ink, typed texts, highlights, and the box of the open question.
  func picture(_ page: PDFPage, _ i: Int) -> Data? {
    let box = chat.flatMap { $0.page == i && $0.rect != .page ? $0.rect : nil }, ink = marks.ink[i].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
    return Editor.pictures(page, encode: { $0.pngData() }) { size, k in
      Editor.shade(marks.highlights.filter { $0.page == i }, size, room: marks.room)
      Editor.draw(ink, marks.texts.filter { $0.page == i }, box, size, k, room: marks.room)
    }?.1
  }

  func save(_ r: Run) {
    do { try store.save(r.saved, r.pdf) } catch {
      if chat?.id == r.q.id { panel.call("error", Failure(id: r.user.id, message: "Not saved: \(error.localizedDescription)")) }
    }
  }

  /// Saves the question with its user turn at once, then the answer about once a second, then the finished answer. `shown`: said in a
  /// call, about this page as it looks now.
  func start(_ q: Question, _ user: Turn, replacing previous: Turn? = nil, shown: (page: Int, png: Data)? = nil) {
    guard let relay = Self.relay, let url = pdfView.document?.documentURL, let pdf = current?.id,
          let page = pdfView.document?.page(at: q.page) else { return }
    let r = Run(q: q, user: user, previous: previous, pdf: pdf)
    run = r
    save(r)
    marks.questions = store.load(pdf)   // its mark shows at once
    if shown == nil || chat?.id == q.id { chat = r.saved }
    showChat()
    let png = shown?.png ?? (q.rect == .page ? picture(page, q.page) : nil) ?? crop(page, q.rect.shown(room: marks.room)), read = shown == nil ? nil : call?.paper, title = self.title ?? "", repository = recents.list.first { $0.id == pdf }?.repository
    r.task = Task {
      var failure: String?
      let paper = await (read ?? Task.detached { PDFDocument(url: url).map { Paper(title: title, document: $0) } }).value
      if let paper {
        var lastSave = Date.distantPast
        do {
          let body = messagesBody(paper: paper, question: r.q, png: png, askedTurn: user.id, call: shown?.page)
          #if DEBUG
          Call.delay = ProcessInfo.processInfo.systemUptime - Call.spokeAt
          #endif
          for try await piece in MarginCore.ask(body: body,
                                                key: "relay", base: relay, repository: repository, session: Self.session) {
            r.reply.content += piece
            call?.answer(r)
            if chat?.id == r.q.id { panel.call("stream", Piece(id: user.id, text: r.reply.content)) }
            if Date().timeIntervalSince(lastSave) > 1 { save(r); lastSave = Date() }
          }
          if !Task.isCancelled { r.reply.incomplete = nil }   // Stop ends the loop without throwing
        } catch {
          if !(error is CancellationError) { failure = Self.plain(error) }
        }
      } else { failure = "Could not read the paper's text." }
      finish(r, failure)
    }
  }

  func finish(_ r: Run, _ failure: String?) {
    run = nil
    if r.unsaid, r.saved.turns.isEmpty { try? store.delete(r.q, r.pdf) } else { save(r) }
    if current?.id == r.pdf { marks.questions = store.load(r.pdf) }
    if chat?.id == r.q.id { chat = r.saved }
    showChat()   // asking is possible again
    if let failure, chat?.id == r.q.id { panel.call("error", Failure(id: r.user.id, message: failure)) }
    call?.answer(r, over: true, failure: failure)
  }

  /// Going to the background: the partial answer is saved now, not up to a second later.
  func saveRun() { if let run { save(run) } }

  static func plain(_ e: Error) -> String {
    switch e as? AskError {
    case .badKey?: return "The key was refused."
    case .noCredit?: return "The account has no credit left."
    case .busy?: return "Claude is busy. Try again in a minute."
    case .offline?: return "No connection. Retry when you are online."
    case .refused?: return "Claude declined to answer this."
    case .other(let m)?: return m
    case nil: return e.localizedDescription
    }
  }

  #if DEBUG
  /// For the UI tests (PDFKit hides the marks from accessibility): the marks on screen, read when asked, as
  /// "x y w h" in the view's points, then " open" while its chat is open; one per line.
  final class Probe: UILabel {
    var read = { "" }
    override var accessibilityLabel: String? { get { read() } set {} }
  }

  /// While a drag moved the column: how far the page's middle was from the middle of the room beside the column, at most.
  lazy var followProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 40, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "follow"
    l.accessibilityIdentifier = "follow"
    l.read = { [weak self] in String(Int(self?.worstGap ?? -2)) }
    view.addSubview(l)
    return l
  }()

  lazy var marksProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 20, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "marks"
    l.accessibilityIdentifier = "marks"
    l.read = { [weak self] in
      guard let self else { return "" }
      return marks.shown.map { m in
        let r = m.convert(m.bounds, to: self.view)
        return String(format: "%.0f %.0f %.0f %.0f", r.minX, r.minY, r.width, r.height) + (m.open ? " open" : "")
      }.joined(separator: "\n")
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: "writing" while an answer is written, else the open question's newest answer, as saved.
  lazy var answerProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 40, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "answer"
    l.accessibilityIdentifier = "answer"
    l.read = { [weak self] in
      guard let self else { return "" }
      if run != nil { return "writing" }
      return chat?.turns.last { $0.role == "assistant" }.map { $0.content + ($0.incomplete == true ? " [incomplete]" : "") } ?? ""
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: the most questions asked from one answer of the open question.
  lazy var branchProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 80, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "branches"
    l.accessibilityIdentifier = "branches"
    l.read = { [weak self] in
      let asked = (self?.chat?.turns ?? []).filter { $0.role == "user" }.compactMap(\.parent)
      return String(Dictionary(grouping: asked) { $0 }.values.map(\.count).max() ?? 0)
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: how many times the laser has moved.
  lazy var laserProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 240, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "laser"
    l.accessibilityIdentifier = "laser"
    l.read = { [weak self] in "\(self?.laser.moves ?? 0)" }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: each typed text on screen, as "page x y w h text" in the view's points.
  lazy var textsProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 260, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "texts"
    l.accessibilityIdentifier = "texts"
    l.read = { [weak self] in
      guard let self else { return "" }
      return marks.shownTexts.map { v in
        let r = v.convert(v.bounds, to: self.view)
        return String(format: "%d %.0f %.0f %.0f %.0f ", v.box.page, r.minX, r.minY, r.width, r.height) + v.box.text
      }.joined(separator: "\n")
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: the tool and the colour, as "pen yellow".
  lazy var toolProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 100, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "tool"
    l.accessibilityIdentifier = "tool"
    l.read = { [weak self] in self.map { "\($0.tool.rawValue) \($0.color)" } ?? "" }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests, which cannot squeeze or double-tap a Pencil: nearly invisible buttons that do what each would do
  /// with that action chosen in Settings, at the middle of the view; and one that is the Esc key.
  lazy var pencilProbes: [UIButton] = [("squeeze", UIPencilPreferredAction.showContextualPalette), ("eraserTap", .switchEraser),
                                       ("previousTap", .switchPrevious), ("esc", nil)].enumerated().map { i, e in
    let b = UIButton(type: .system, primaryAction: UIAction(title: e.0) { [weak self] _ in
      guard let self else { return }
      guard let action = e.1 else { return LiveStandIn.escape() }
      pencil(action, at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
    })
    b.frame = CGRect(x: 0, y: 160 + 24 * i, width: 120, height: 20)
    b.alpha = 0.02
    b.accessibilityIdentifier = e.0
    view.addSubview(b)
    return b
  }

  /// For the UI tests: each highlighted line on screen, as "x y w h colour page" (and "strike") in the view's points.
  lazy var highlightsProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 120, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "highlights"
    l.accessibilityIdentifier = "highlights"
    l.read = { [weak self] in
      guard let self else { return "" }
      return marks.shownShades.map { v in
        let r = v.convert(v.bounds, to: self.view)
        return String(format: "%.0f %.0f %.0f %.0f %@ %d", r.minX, r.minY, r.width, r.height, v.highlight.color, v.highlight.page) + (v.highlight.strike == true ? " strike" : "")
      }.joined(separator: "\n")
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests, a live deck: the shape a drag draws; each mark as "page shape state x y dot|shape", x and y its bubble's
  /// middle in the view; each message as "mark|text"; how many changed parts are lit; and how many strokes the last mark has.
  lazy var liveProbes: [Probe] = [
    ("liveTool", { [weak self] in self?.liveShape?.rawValue ?? "none" }),
    ("liveMarks", { [weak self] in
      guard let self else { return "" }
      return marks.live.map { s in
        let b = self.marks.shownBubbles.first { $0.shown.mark.id == s.mark.id }
        let c = b.map { $0.superview!.convert($0.center, to: self.view) } ?? .zero
        return String(format: "%d %@ %@ %.0f %.0f %@", s.mark.page, s.mark.shape.rawValue, s.state, c.x, c.y, s.showsShape ? "shape" : "dot")
      }.joined(separator: "\n")
    }),
    ("liveMessages", { [weak self] in
      (self?.live?.folder.marks() ?? []).flatMap { m in m.messages.map { "\(m.id)|" + $0.text.replacingOccurrences(of: "\n", with: "⏎") } }.joined(separator: "\n")
    }),
    ("liveLit", { [weak self] in "\(self?.marks.lit.count ?? 0)" }),
    ("liveStrokes", { [weak self] in "\(self?.live?.marks.last?.strokes.count ?? 0)" }),
    ("editSent", { Editor.sent }),
    ("callSent", { Call.sent }),
    ("callVoices", { Voice.said.joined(separator: " ") }),
    ("callDelay", { String(format: "%.2f", Call.delay) }),
    ("talk", { [weak self] in   // the open edit, a line per turn
      (self?.editor?.talks.first { $0.id == self?.talk }?.turns ?? []).map { "\($0.role) \($0.state ?? "-"): \($0.content)" }.joined(separator: "\n")
    }),
  ].enumerated().map { i, e in
    let l = Probe(frame: CGRect(x: 0, y: 420 + 20 * i, width: 200, height: 20))
    l.alpha = 0.02
    l.text = e.0
    l.accessibilityIdentifier = e.0
    l.read = e.1
    view.addSubview(l)
    return l
  }

  /// For the UI tests: each page shown with ink, as "page strokes".
  lazy var inkProbe: Probe = {
    let l = Probe(frame: CGRect(x: 0, y: 140, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "ink"
    l.accessibilityIdentifier = "ink"
    l.read = { [weak self] in
      (self?.marks.shownInk ?? []).filter { !$0.canvas.drawing.strokes.isEmpty }
        .map { "\($0.page) \($0.canvas.drawing.strokes.count)" }.joined(separator: "\n")
    }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: how page 1 begins, which tells one build of a document from the next.
  lazy var buildProbe: Probe = {
    let l = Probe(frame: CGRect(x: 210, y: 160, width: 200, height: 20))
    l.alpha = 0.02
    l.text = "build"
    l.accessibilityIdentifier = "build"
    l.read = { [weak self] in String((self?.pdfView.document?.page(at: 0)?.string ?? "").prefix { $0 != "." }) }
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: the place as "page y scale".
  lazy var placeLabel: UILabel = {
    let l = UILabel(frame: CGRect(x: 0, y: 0, width: 200, height: 20))
    l.alpha = 0.02
    l.accessibilityIdentifier = "place"
    view.addSubview(l)
    return l
  }()

  /// For the UI tests: three pages of text, each with a red square in the middle; page 2 is turned by 90 degrees. With
  /// `-long`, 40 wide pages, as slides are (the Pages strip's jump showed with these, not with 40 tall pages).
  /// `edited`: the same after an edit (`-document`).
  static func demoData(password: String? = nil, edited: Bool = false) -> Data {
    let text = (edited ? "Edited page" : "Page") + " %d. The discount rate rho satisfies rho = 1/beta - 1, where beta is the factor by which "
      + "the household weighs next year's consumption against this year's."
    let format = UIGraphicsPDFRendererFormat()
    if let password {
      format.documentInfo = [kCGPDFContextUserPassword as String: password, kCGPDFContextOwnerPassword as String: password]
    }
    let long = CommandLine.arguments.contains("-long")
    let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: long ? 344 : 792), format: format).pdfData { ctx in
      for n in 1...(long ? 40 : 3) {
        ctx.beginPage()
        (String(format: text, n) as NSString).draw(in: CGRect(x: 72, y: 72, width: 468, height: 300),
                                                   withAttributes: [.font: UIFont.systemFont(ofSize: 22)])
        UIColor.red.setFill()
        UIRectFill(CGRect(x: 256, y: 346, width: 100, height: 100))
      }
    }
    if password != nil { return data }
    let doc = PDFDocument(data: data)!
    doc.page(at: 1)?.rotation = 90
    return doc.dataRepresentation()!
  }
  #endif
}

/// The column's left edge, to be dragged: a strip over it, `out` points of it on the page's side, with a short bar that says so. The edge
/// lights up under the pointer and while it is held.
final class Grip: UIView, UIPointerInteractionDelegate {
  static let out: CGFloat = 8
  private let bar = UIView(), edge = UIView()
  private var over = false { didSet { light() } }
  var held = false { didSet { light() } }

  init() {
    super.init(frame: .zero)
    bar.layer.cornerRadius = 2.5
    for v in [edge, bar] { v.isUserInteractionEnabled = false; addSubview(v) }
    addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
    addInteraction(UIPointerInteraction(delegate: self))
    light()
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    edge.frame = CGRect(x: Self.out - 1, y: 0, width: 3, height: bounds.height)
    bar.frame = CGRect(x: Self.out + 4, y: bounds.midY - 24, width: 5, height: 48)
  }

  private func light() {
    let on = over || held, clay = UIColor(red: 198 / 255, green: 97 / 255, blue: 63 / 255, alpha: 1)
    edge.backgroundColor = on ? clay : .clear
    bar.backgroundColor = on ? clay : .tertiaryLabel
  }

  @objc private func hover(_ g: UIHoverGestureRecognizer) {
    over = [.began, .changed].contains(g.state)
    #if targetEnvironment(macCatalyst)
    (over ? NSCursor.resizeLeftRight : .arrow).set()
    #endif
  }

  func pointerInteraction(_ i: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
    let s = UIPointerStyle(shape: .roundedRect(CGRect(x: -2, y: -16, width: 4, height: 32), radius: 2))
    s.accessories = [.arrow(.left), .arrow(.right)]
    return s
  }
}
