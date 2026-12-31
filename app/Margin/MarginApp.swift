import UIKit
import PDFKit
import PencilKit
import MarginCore

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
  /// ⌘? and the Help menu show the cheat sheet, in place of the system's item, which has no help to show.
  override func buildMenu(with builder: UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard builder.system == .main else { return }
    builder.remove(menu: .format)   // its Bigger and Smaller have the zoom's keys, and nothing here has a font to change
    builder.insertChild(UIMenu(options: .displayInline, children: [   // Preview's names and keys
      UIKeyCommand(title: "Continuous Scroll", action: #selector(ReaderController.scrollPages), input: "1", modifierFlags: .command),
      UIKeyCommand(title: "Single Page", action: #selector(ReaderController.singlePage), input: "2", modifierFlags: .command),
    ]), atStartOfMenu: .view)
    builder.insertChild(UIMenu(options: .displayInline, children: [
      UIKeyCommand(title: "Zoom In", action: #selector(ReaderController.zoomIn), input: "+", modifierFlags: .command),
      UIKeyCommand(title: "Zoom Out", action: #selector(ReaderController.zoomOut), input: "-", modifierFlags: .command),
      UIKeyCommand(title: "Fit Width", action: #selector(ReaderController.zoomToFit), input: "0", modifierFlags: .command),
    ]), atStartOfMenu: .view)
    builder.replaceChildren(ofMenu: .help) { _ in
      [UIKeyCommand(title: CheatSheet.name, action: #selector(cheatSheet), input: "?", modifierFlags: .command)]
    }
  }

  /// The "?" button and the Help menu: shows the cheat sheet, or closes it. Here, since a scene's delegate is not asked for a
  /// menu's actions.
  @objc func cheatSheet() {
    guard let nav = UIApplication.shared.connectedScenes.lazy.compactMap({ $0.delegate as? SceneDelegate }).first?.nav else { return }
    if let open = nav.presentedViewController {
      if open is CheatSheet { open.dismiss(animated: true) }
    } else if let top = nav.topViewController { top.present(CheatSheet(over: top), animated: true) }
  }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  let reader = ReaderController()
  lazy var nav = UINavigationController(rootViewController: home())
  /// The first screen. Carrel's app puts its own here.
  func home() -> UIViewController { LibraryController(reader: reader) }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    guard let scene = scene as? UIWindowScene else { return }
    let w = UIWindow(windowScene: scene)
    w.rootViewController = nav
    w.makeKeyAndVisible()
    window = w
    if ReaderController.mac {   // there a window behind another app's stays in the foreground: the app coming to the front is what tells
      NotificationCenter.default.addObserver(forName: .init("NSApplicationDidBecomeActiveNotification"), object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.reader.editor?.refresh() }
      }
    }
    #if DEBUG
    if demo() { return }
    #endif
    // Only now, never under `-demo`: the UI tests must not touch the real shared folder.
    reader.recents.mirror = reader.store.shared
    (nav.viewControllers.first as? LibraryController)?.reload()
    reader.mirrorAll()
    if let c = options.urlContexts.first { read(c.url, inPlace: c.options.openInPlace) } else { reopen() }
  }

  /// The app starts on the PDF opened last, at its place, with the library one step back (asked for by the person).
  /// Only over Margin's own library: Carrel's first screen stays its own.
  func reopen() {
    #if DEBUG
    if CommandLine.arguments.contains("-library") { return }   // UI tests that start on the library
    #endif
    guard nav.viewControllers.first is LibraryController,
          let last = reader.recents.list.max(by: { $0.openedAt < $1.openedAt }) else { return }
    reader.reopening = true
    reader.open(last)
    nav.pushViewController(reader, animated: false)
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if let c = contexts.first { read(c.url, inPlace: c.options.openInPlace) }
  }

  /// A PDF handed over from Files, Mail or the share sheet opens straight away, over the library.
  func read(_ url: URL, inPlace: Bool) {
    nav.popToRootViewController(animated: false)
    reader.open(url, inPlace: inPlace)
    nav.pushViewController(reader, animated: false)
  }

  func sceneWillEnterForeground(_ scene: UIScene) { reader.reloadAnnotations(); reader.editor?.refresh() }

  func sceneDidEnterBackground(_ scene: UIScene) { reader.dictation.leave(); reader.call?.end("The call has ended: the app left the screen."); reader.texts.end(); reader.savePlace(); reader.marks.flush(); reader.saveRun(); reader.recents.sync() }

  #if DEBUG
  /// For the UI tests. The app starts on the PDF opened last; `-library` keeps it on the library. `-demo` starts afresh and opens a generated PDF as a copy handed over (the Mail path); with
  /// `-turned` it then goes to page 2, with `-zoom` it zooms in twice; `-drag none` or `-drag scroll` limits what one finger does (without it: everything, a double tap's zoom too); `-locked` makes it need the password "margin"; `-mark` adds a question asked before, boxed
  /// on page 1's red square, and one in page 2's top left corner. `-gone` deletes the last PDF's
  /// own copy, so tapping it in the library finds it gone. `-stub`
  /// answers without the relay (`StubAnswers`), also without `-demo`, and with
  /// `-offline` (`-offline2`) the first (second) ask finds no connection. `-shared` shares chats and the library
  /// through a fresh folder in which another device has saved a question, a highlight, a text and ink on page 1 and a paper of
  /// its own, "From the iPad" (a picked folder is never used under `-demo`). `-spanning` highlights from page 1 into page 2.
  /// `-ink` saves a stroke on pages 1 and 2; `-clearink` then erases page 1's on its canvas. `-document` (with `-stub`)
  /// opens the stub relay's document in edit mode instead, which leaving the app changes with `-changed`; with `-unreachable` the relay is gone after that; `-compact` makes the window 375 points wide; `-live` a live deck in a temporary folder, with buttons that act
  /// as the plugin (`LiveStandIn`).
  func demo() -> Bool {
    let args = CommandLine.arguments, fm = FileManager.default
    if args.contains("-gone"), let f = reader.recents.list.first?.ownFile {
      try? fm.removeItem(at: ReaderController.documents.appendingPathComponent(f))
    }
    if args.contains("-stub") {
      let c = URLSessionConfiguration.ephemeral
      c.protocolClasses = [StubAnswers.self]
      ReaderController.session = URLSession(configuration: c)
      ReaderController.relay = URL(string: "http://stub")
      (StubAnswers.before, StubAnswers.after) = (ReaderController.demoData(), ReaderController.demoData(edited: true))
    }
    guard args.contains("-demo") else { return false }
    reader.guide.look = .off
    reader.inkWidth = 2.5
    reader.fingerTap = args.firstIndex(of: "-tap").flatMap { FingerTap(rawValue: args[$0 + 1]) } ?? .bars
    Ear.language = "en-US"
    reader.fingerDrag = args.firstIndex(of: "-drag").flatMap { FingerDrag(rawValue: args[$0 + 1]) } ?? .free   // most tests scroll with one
    reader.doubleTapZooms = !args.contains("-drag")
    for k in ["columnShare", "columnFull", "tabs", "editAuto", "typingHelp", "onePage.slides", "onePage.pages"] { UserDefaults.standard.removeObject(forKey: k) }   // else a test that drags the column wider leaves it so for the next
    reader.recents.forget()   // no removals noted: they would reach the shared folder at the next normal launch
    for f in (try? fm.contentsOfDirectory(at: ReaderController.documents, includingPropertiesForKeys: nil)) ?? [] {
      try? fm.removeItem(at: f)
    }
    try? fm.removeItem(at: ReaderController.chatsFolder)
    // never a folder picked by hand; `-shared` gives a fresh one, where "another device" saves a question
    let shared = fm.temporaryDirectory.appendingPathComponent("Shared")
    try? fm.removeItem(at: shared)
    reader.store = ChatStore(local: ReaderController.chatsFolder, shared: args.contains("-shared") ? shared : nil)
    reader.annotations = AnnotationStore(local: ReaderController.chatsFolder, shared: args.contains("-shared") ? shared : nil)
    if args.contains("-shared") {   // the other device's paper: its copy in PDFs/ and its entry in library.json
      try? fm.createDirectory(at: shared.appendingPathComponent("PDFs"), withIntermediateDirectories: true)
      let d = ReaderController.demoData(), doc = CGPDFDocument(CGDataProvider(data: d as CFData)!)!, id = pdfID(doc, data: d)
      try? d.write(to: shared.appendingPathComponent("PDFs/\(id).pdf"))
      let other = Recents(UserDefaults(suiteName: "margin-other-device")!)
      other.forget()
      other.mirror = shared
      other.opened(Recent(id: id, name: "From the iPad", bookmark: nil, ownFile: nil))
      other.sync()
      reader.recents.mirror = shared
    }
    NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
      if args.contains("-changed") { StubAnswers.edited = true }
      StubAnswers.away = args.contains("-unreachable")
    }
    if args.contains("-document") {
      reader.openDocument(StubAnswers.document)
      nav.pushViewController(reader, animated: false)
    }
    if args.contains("-live") {
      standIn = LiveStandIn(reader)
      reader.openLive(LiveStandIn.id)
      nav.pushViewController(reader, animated: false)
    }
    let url = fm.temporaryDirectory.appendingPathComponent("Demo.pdf")
    try? ReaderController.demoData(password: args.contains("-locked") ? "margin" : nil).write(to: url)
    if !args.contains("-live"), !args.contains("-document") { read(url, inPlace: false) }
    if args.contains("-compact"), let w = window {   // a window of a third of the screen, which XCUITest cannot make
      w.traitOverrides.horizontalSizeClass = .compact
      w.frame.size.width = 375
    }
    if args.contains("-zoom") {   // a pinch, which XCUITest's pinch did not make
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reader.pdfView.scaleFactor *= 2 }
    }
    if args.contains("-mark") {   // a question asked before, its box on page 1's red square
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
        guard let pdf = reader.current?.id else { return }
        let q = Question(page: 0, rect: MarkRect(x: 256 / 612, y: 346 / 792, w: 100 / 612, h: 100 / 792), text: "",
                         turns: [Turn(id: "u", role: "user", content: "What is the square?"),
                                 Turn(id: "a", role: "assistant", content: "A red square.", parent: "u")])
        try? reader.store.save(q, pdf)
        // and one on page 2 (turned), wide and in the top left corner of the page as shown
        try? reader.store.save(Question(page: 1, rect: MarkRect(x: 0.05, y: 0.05, w: 0.4, h: 0.2), text: ""), pdf)
        reader.marks.questions = reader.store.load(pdf)
      }
    }
    if args.contains("-shared") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
        guard let pdf = reader.current?.id else { return }
        let q = Question(page: 0, rect: MarkRect(x: 0.1, y: 0.1, w: 0.3, h: 0.1), text: "")
        try? ChatStore(local: shared, shared: nil).save(q, pdf)
        reader.marks.questions = reader.store.load(pdf)
        // and a highlight and a page of ink
        let other = AnnotationStore(local: shared, shared: nil)
        try? other.save(Highlight(page: 0, color: "blue", rects: [MarkRect(x: 0.1, y: 0.3, w: 0.5, h: 0.03)]), pdf)
        try? other.saveInk(PageInk(page: 0, data: Self.demoInk()), pdf)
        try? other.save(TextBox(page: 0, x: 0.1, y: 0.7, text: "From the iPad", color: "blue"), pdf)
        let a = reader.annotations.load(pdf)
        reader.marks.highlights = a.highlights
        reader.marks.texts = a.texts
        reader.marks.ink = a.ink.mapValues(\.data)
      }
    }
    if args.contains("-spanning") {   // a green highlight from page 1's first character into page 2
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
        guard let doc = reader.pdfView.document, let p1 = doc.page(at: 0), let p2 = doc.page(at: 1),
              let sel = doc.selection(from: p1, atCharacterIndex: 0, to: p2, atCharacterIndex: 20) else { return }
        reader.highlight(sel, color: "green")
      }
    }
    if args.contains("-ink") {   // a stroke across page 1 and one across page 2, saved before; `-clearink` erases page 1's
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
        guard let pdf = reader.current?.id else { return }
        for page in [0, 1] { try? reader.annotations.saveInk(PageInk(page: page, data: Self.demoInk()), pdf) }
        reader.marks.ink = reader.annotations.load(pdf).ink.mapValues(\.data)
        if args.contains("-clearink") { reader.marks.shownInk.first { $0.page == 0 }?.canvas.drawing = PKDrawing() }
      }
    }
    if args.contains("-turned") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reader.pdfView.go(to: self.reader.pdfView.document!.page(at: 1)!) }
    }
    return true
  }

  /// `-live`: kept here, since its buttons and its heartbeat need it.
  var standIn: LiveStandIn?

  /// One straight stroke, 190 points long, 500 points down the page.
  static func demoInk() -> Data {
    let pts = (0..<20).map { PKStrokePoint(location: CGPoint(x: 100 + Double($0) * 10, y: 500), timeOffset: Double($0) * 0.01,
                                           size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
    return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: pts, creationDate: Date()))])
      .dataRepresentation()
  }
  #endif
}

#if DEBUG
/// For the UI tests (`-stub`): each answer is "Answer n: …" with an equation, in eight pieces half a second apart, so
/// there is time to press Stop. With `-offline` the first one fails as if there were no connection, with `-offline2`
/// the second, with `-gone` all of them. With `-draws` a diagram and a plot follow the words. It knows one repository, "Model code", and an answer asked with one ends in "(Read <name>.)".
final class StubAnswers: URLProtocol {
  static var count = 0
  private var stopped = false
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    if Self.away { return client!.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)) }
    if request.url?.path.hasSuffix("/speech") == true, CommandLine.arguments.contains("-busyvoice") { return slowly() }
    if let data = fixed() {
      client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                          cacheStoragePolicy: .notAllowed)
      client!.urlProtocol(self, didLoad: data)
      return client!.urlProtocolDidFinishLoading(self)
    }
    Self.count += 1
    let args = CommandLine.arguments, failing = args.contains("-offline") ? 1 : args.contains("-offline2") ? 2 : 0
    if Self.count == failing || args.contains("-gone") {
      return client!.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    let more = args.contains("-busyvoice") ? [" This is the second sentence.", " This is the third one.", " And this is the last."] : []
    let pieces = ["Answer \(Self.count): ", "the discount ", "rate is ", "$\\rho = 1/\\beta - 1$", ", so a ", "patient household ",
                  "has a low ", "$\\rho$."]
      + (args.contains("-draws") ? ["\n\n```mermaid\nflowchart LR\n  A[Saves] -->", " B[Consumes]\n```\n\n```vega-lite\n{\"data\": {\"sequence\": {\"start\": 0, \"stop\": 9, \"as\": \"k\"}}, ",
          "\"mark\": \"line\", \"encoding\": {\"x\": {\"field\": \"k\", \"type\": \"quantitative\"}, \"y\": {\"field\": \"k\", \"type\": \"quantitative\"}}}\n```\n"] : [])
      + (request.value(forHTTPHeaderField: "X-Relay-Repository").map { [" (Read \($0).)"] } ?? []) + more
    client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                                          headerFields: ["content-type": "text/event-stream"])!,
                        cacheStoragePolicy: .notAllowed)
    func send(_ obj: [String: Any]) {
      let line = "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self) + "\n\n"
      client?.urlProtocol(self, didLoad: Data(line.utf8))
    }
    DispatchQueue.global().async { [self] in
      for p in pieces {
        Thread.sleep(forTimeInterval: 0.5)
        if stopped { return }
        send(["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": p]])
      }
      send(["type": "message_delta", "delta": ["stop_reason": "end_turn"]])
      send(["type": "message_stop"])
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  override func stopLoading() { stopped = true }

  /// `-busyvoice`: 3 seconds a sentence and one at a time, as the relay makes them, and too late for a request that waited too long.
  private static let voice = DispatchQueue(label: "voice")
  private func slowly() {
    let asked = Date()
    Self.voice.async { [self] in
      Thread.sleep(forTimeInterval: 3)
      if stopped { return }
      if Date().timeIntervalSince(asked) > request.timeoutInterval { client?.urlProtocol(self, didFailWithError: URLError(.timedOut)); return }
      client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: silence)
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  /// The relay's short answers. It has three documents, one of them in an archive, all the same PDF; an edit takes one look ("working") and is then done, and the
  /// document's pages say "Edited page"; the next one undoes it. With `-unsure` the first edit changes nothing and asks back; with
  /// `-slow` none is ever done, with `-later` each takes 20 s, with `-fails` the first one fails, with `-wordy` every answer is
  /// the same few lines.
  /// The relay's voice: two seconds without a sound, as 16-bit mono WAV.
  private var silence: Data {
    var wav = Data("RIFF".utf8)
    func add(_ v: Int, _ bytes: Int) { for i in 0..<bytes { wav.append(UInt8(v >> (8 * i) & 255)) } }
    add(36 + 32_000, 4)
    wav += Data("WAVEfmt ".utf8)
    for (v, bytes) in [(16, 4), (1, 2), (1, 2), (8_000, 4), (16_000, 4), (2, 2), (16, 2)] { add(v, bytes) }
    wav += Data("data".utf8)
    add(32_000, 4)
    return wav + Data(count: 32_000)
  }

  static let document = "Talks/labor/main.typ"
  static var edited = false, away = false, looks = 0, edits = 0
  static var before = Data(), after = Data()   // set by `demo()`
  private func fixed() -> Data? {
    let path = request.url?.path ?? ""
    if path.hasSuffix("/health") { return Data(#"{"ok":true}"#.utf8) }
    if path.hasSuffix("/speech") { return silence }
    if path.hasSuffix("/repositories") { return Data(#"{"repositories":["Model code"]}"#.utf8) }
    if path.hasSuffix("/documents") { return Data("{\"documents\":[\"\(Self.document)\",\"Lectures/Botany/syllabus.tex\",\"Talks/archive/growth/main.typ\"]}".utf8) }
    if path.hasSuffix("/pdf") { return Self.edited ? Self.after : Self.before }
    guard path.contains("/v1/edits") else { return nil }
    if path.hasSuffix("/edits"), request.httpMethod != "POST" { return Data(#"{"edits":[]}"#.utf8) }
    if request.httpMethod == "POST" { Self.looks = 0; Self.edits += 1 } else { Self.looks += 1 }
    if Self.edits == 1, CommandLine.arguments.contains("-unsure") {
      return Data(#"{"id":"x","state":"\#(Self.looks < 2 ? "working" : "unchanged")","note":"I changed nothing: which of the two do you mean?"}"#.utf8)
    }
    if Self.edits == 1, CommandLine.arguments.contains("-fails") {
      return Data(#"{"id":"x","state":"\#(Self.looks < 2 ? "working" : "failed")","note":"It did not build."}"#.utf8)
    }
    let last = CommandLine.arguments.contains("-slow") ? Int.max : CommandLine.arguments.contains("-later") ? 20 : 2
    if Self.looks == last { Self.edited.toggle() }
    let state = Self.looks < last ? "working" : "done"
    let note = CommandLine.arguments.contains("-wordy")
      ? "I moved the red square to the left, made the sentence on the discount rate shorter, and gave the page a title. I left the size of the text alone: which one do you want, 20 or 24 points?"
      : Self.edited ? "Edited the page." : "Undone."
    return Data("{\"id\":\"x\",\"state\":\"\(state)\",\"note\":\"\(note)\",\"commit\":\"c1\"}".utf8)
  }
}
#endif

#if DEBUG
/// For the UI tests (`-live`): the plugin's side of a live deck made from the demo PDF, in a temporary folder. It beats every
/// second until `quiet`; `build` puts a page in front, as an edit might; `editPage` changes page 1's text; `answer`, `done` and `fail` answer the last mark;
/// `escape` is the Esc key; `stop` ends live mode; `buildLater` builds in 2 s, with the deck closed by then;
/// `lock` keeps marks from being saved. With `-unbuilt` the deck has an error and no PDF until `firstBuild`.
@MainActor final class LiveStandIn {
  static let id = documentID("/repo/talk/main.typ")
  let folder: LiveFolder
  private var beating: Timer?

  init(_ reader: ReaderController) {
    ReaderController.canBeLive = true
    LiveDeck.root = FileManager.default.temporaryDirectory.appendingPathComponent("Live")
    folder = LiveFolder(LiveDeck.root.appendingPathComponent(Self.id))
    lock(false)   // a test may have left it locked
    try? FileManager.default.removeItem(at: LiveDeck.root)
    try! FileManager.default.createDirectory(at: folder.url.appendingPathComponent("replies"), withIntermediateDirectories: true)
    if !CommandLine.arguments.contains("-unbuilt") { firstBuild() }
    beat()
    beating = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }
    let acts: [(String, () -> Void)] = [("build", { [weak self] in self?.build() }), ("editPage", { [weak self] in self?.build(edit: true) }), ("quiet", { [weak self] in self?.beating?.invalidate() }),
                                       ("answer", { [weak self] in self?.reply("answer", "Yes, it is. The sentence names the wage, the price and the productivity, in that order, and the figure beside it shows the same three.") }),
                                       ("done", { [weak self] in self?.reply("done", "Cut.") }), ("fail", { [weak self] in self?.reply("failed", "Could not.") }),
                                       ("escape", Self.escape), ("stop", { [weak self] in self?.stop() }),
                                       ("buildLater", { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.build() } }),
                                       ("firstBuild", { [weak self] in self?.firstBuild(); self?.beat() }),
                                       ("lock", { [weak self] in self?.lock(true) }), ("unlock", { [weak self] in self?.lock(false) }),
                                       ("unlockLater", { [weak self] in
                                         DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.lock(false) }
                                         DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self?.lock(true) }
                                       })]
    for (i, (name, act)) in acts.enumerated() {
      let b = UIButton(type: .system, primaryAction: UIAction(title: name) { _ in act() })
      b.frame = CGRect(x: 0, y: 300 + 24 * i, width: 120, height: 20)
      b.alpha = 0.02
      b.accessibilityIdentifier = name
      reader.loadViewIfNeeded()
      reader.view.addSubview(b)
    }
  }

  private func firstBuild() { try! ReaderController.demoData().write(to: folder.pdf, options: .atomic) }

  /// Marks cannot be saved while it is locked.
  private func lock(_ on: Bool) {
    let marks = folder.url.appendingPathComponent("marks")
    try? FileManager.default.createDirectory(at: marks, withIntermediateDirectories: true)
    try? FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: marks.path)
  }

  private func stop() { beating?.invalidate(); beat(Date(timeIntervalSince1970: 0)) }

  private func beat(_ at: Date = Date()) {
    let now = at.formatted(.iso8601)
    let error = FileManager.default.fileExists(atPath: folder.pdf.path) ? "" : #","error":"error: unclosed delimiter\n  main.typ:11:4""#
    try! Data(#"{"main":"/repo/talk/main.typ","root":"/repo","session":"s","beat":"\#(now)"\#(error)}"#.utf8)
      .write(to: folder.url.appendingPathComponent("live.json"), options: .atomic)
  }

  /// XCUITest cannot press Esc on an iPad: this runs the first Esc command that the responder chain offers, as UIKit does.
  static func escape() {
    var r = UIResponder.first
    while let now = r {
      if let c = now.keyCommands?.first(where: { $0.input == UIKeyCommand.inputEscape }) { _ = now.perform(c.action, with: c); return }
      r = now.next
    }
  }

  /// Claude's answer to the last mark's newest message.
  private func reply(_ state: String, _ text: String) {
    guard let m = folder.marks().last, let to = m.messages.last?.id else { return }
    let r = LiveReply(state: state, turns: (folder.replies()[m.id]?.turns ?? []) + [.init(to: to, text: text)])
    try! JSONEncoder().encode(r).write(to: folder.url.appendingPathComponent("replies/\(m.id).json"), options: .atomic)
  }

  private func build(edit: Bool = false) {
    let doc = PDFDocument(url: folder.pdf)!, page = PDFDocument(data: ReaderController.demoData(edited: true))!.page(at: 0)!
    if edit { doc.removePage(at: 0) }
    doc.insert(page, at: 0)
    try! doc.dataRepresentation()!.write(to: folder.pdf, options: .atomic)
  }
}
#endif
