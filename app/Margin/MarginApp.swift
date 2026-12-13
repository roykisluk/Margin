import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  let reader = ReaderController()
  lazy var nav = UINavigationController(rootViewController: LibraryController(reader: reader))

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    guard let scene = scene as? UIWindowScene else { return }
    let w = UIWindow(windowScene: scene)
    w.rootViewController = nav
    w.makeKeyAndVisible()
    window = w
    #if DEBUG
    if demo() { return }
    #endif
    if let c = options.urlContexts.first { read(c.url, inPlace: c.options.openInPlace) }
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

  func sceneDidEnterBackground(_ scene: UIScene) { reader.savePlace() }

  #if DEBUG
  /// For the UI tests. The app starts on the library. `-demo` starts afresh and opens a generated PDF as a copy handed over (the Mail path); with
  /// `-turned` it then goes to page 2, with `-zoom` it zooms in twice; `-locked` makes it need the password "margin". `-gone` deletes the last PDF's
  /// own copy, so tapping it in the library finds it gone.
  func demo() -> Bool {
    let args = CommandLine.arguments, fm = FileManager.default
    if args.contains("-gone"), let f = reader.recents.list.first?.ownFile {
      try? fm.removeItem(at: ReaderController.documents.appendingPathComponent(f))
    }
    guard args.contains("-demo") else { return false }
    reader.recents.list.forEach { reader.recents.remove($0.id) }
    for f in (try? fm.contentsOfDirectory(at: ReaderController.documents, includingPropertiesForKeys: nil)) ?? [] {
      try? fm.removeItem(at: f)
    }
    try? fm.removeItem(at: ReaderController.chatsFolder)
    let url = fm.temporaryDirectory.appendingPathComponent("Demo.pdf")
    try? ReaderController.demoData(password: args.contains("-locked") ? "margin" : nil).write(to: url)
    read(url, inPlace: false)
    if args.contains("-zoom") {   // a pinch, which XCUITest's pinch did not make
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reader.pdfView.scaleFactor *= 2 }
    }
    if args.contains("-turned") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reader.pdfView.go(to: self.reader.pdfView.document!.page(at: 1)!) }
    }
    return true
  }
  #endif
}
