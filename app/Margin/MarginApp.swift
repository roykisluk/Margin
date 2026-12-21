import UIKit
import PencilKit
import MarginCore

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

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

  func sceneWillEnterForeground(_ scene: UIScene) { reader.reloadAnnotations() }

  func sceneDidEnterBackground(_ scene: UIScene) { reader.savePlace(); reader.marks.flush(); reader.saveRun(); reader.recents.sync() }

  #if DEBUG
  /// For the UI tests. The app starts on the PDF opened last; `-library` keeps it on the library. `-demo` starts afresh and opens a generated PDF as a copy handed over (the Mail path); with
  /// `-turned` it then goes to page 2, with `-zoom` it zooms in twice; `-locked` makes it need the password "margin"; `-mark` adds a question asked before, boxed
  /// on page 1's red square, and one in page 2's top left corner. `-gone` deletes the last PDF's
  /// own copy, so tapping it in the library finds it gone. `-stub` answers without the relay (`StubAnswers`), and with
  /// `-offline` (`-offline2`) the first (second) ask finds no connection. `-shared` shares chats and the library
  /// through a fresh folder in which another device has saved a question, a highlight and ink on page 1 and a paper of
  /// its own, "From the iPad" (a picked folder is never used under `-demo`). `-spanning` highlights from page 1 into page 2.
  /// `-ink` saves a stroke on pages 1 and 2; `-clearink` then erases page 1's on its canvas. `-document` (with `-stub`)
  /// opens the stub relay's document in edit mode instead.
  func demo() -> Bool {
    let args = CommandLine.arguments, fm = FileManager.default
    if args.contains("-gone"), let f = reader.recents.list.first?.ownFile {
      try? fm.removeItem(at: ReaderController.documents.appendingPathComponent(f))
    }
    guard args.contains("-demo") else { return false }
    if args.contains("-stub") {
      let c = URLSessionConfiguration.ephemeral
      c.protocolClasses = [StubAnswers.self]
      ReaderController.session = URLSession(configuration: c)
      ReaderController.relay = URL(string: "http://stub")
    }
    reader.guide.look = .off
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
    if args.contains("-stub") { (StubAnswers.before, StubAnswers.after) = (ReaderController.demoData(), ReaderController.demoData(edited: true)) }
    if args.contains("-document") {
      reader.openDocument(StubAnswers.document)
      nav.pushViewController(reader, animated: false)
      return true
    }
    let url = fm.temporaryDirectory.appendingPathComponent("Demo.pdf")
    try? ReaderController.demoData(password: args.contains("-locked") ? "margin" : nil).write(to: url)
    read(url, inPlace: false)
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
        let a = reader.annotations.load(pdf)
        reader.marks.highlights = a.highlights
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
/// the second. It knows one repository, "Model code", and an answer asked with one ends in "(Read <name>.)".
final class StubAnswers: URLProtocol {
  static var count = 0
  private var stopped = false
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    if let data = fixed() {
      client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                          cacheStoragePolicy: .notAllowed)
      client!.urlProtocol(self, didLoad: data)
      return client!.urlProtocolDidFinishLoading(self)
    }
    Self.count += 1
    let args = CommandLine.arguments, failing = args.contains("-offline") ? 1 : args.contains("-offline2") ? 2 : 0
    if Self.count == failing {
      return client!.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    let pieces = ["Answer \(Self.count): ", "the discount ", "rate is ", "$\\rho = 1/\\beta - 1$", ", so a ", "patient household ",
                  "has a low ", "$\\rho$."]
      + (request.value(forHTTPHeaderField: "X-Relay-Repository").map { [" (Read \($0).)"] } ?? [])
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

  /// The relay's short answers. It has one document; an edit takes one look ("working") and is then done, and the
  /// document's pages say "Edited page"; the next one undoes it.
  static let document = "Talks/labor/main.typ"
  static var edited = false, looks = 0
  static var before = Data(), after = Data()   // set by `demo()`
  private func fixed() -> Data? {
    let path = request.url?.path ?? ""
    if path.hasSuffix("/repositories") { return Data(#"{"repositories":["Model code"]}"#.utf8) }
    if path.hasSuffix("/documents") { return Data("{\"documents\":[\"\(Self.document)\"]}".utf8) }
    if path.hasSuffix("/pdf") { return Self.edited ? Self.after : Self.before }
    guard path.contains("/v1/edits") else { return nil }
    if path.hasSuffix("/edits"), request.httpMethod != "POST" { return Data(#"{"edits":[]}"#.utf8) }
    if request.httpMethod == "POST" { Self.looks = 0 } else { Self.looks += 1 }
    if Self.looks == 2 { Self.edited.toggle() }
    let state = Self.looks < 2 ? "working" : "done"
    return Data("{\"id\":\"x\",\"state\":\"\(state)\",\"note\":\"\(Self.edited ? "Edited the page." : "Undone.")\",\"commit\":\"c1\"}".utf8)
  }
}
#endif
