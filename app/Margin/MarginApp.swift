import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  let reader = ReaderController()

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    guard let scene = scene as? UIWindowScene else { return }
    let w = UIWindow(windowScene: scene)
    w.rootViewController = UINavigationController(rootViewController: reader)
    w.makeKeyAndVisible()
    window = w
    #if DEBUG
    if demo() { return }
    #endif
    if let c = options.urlContexts.first { reader.open(c.url, inPlace: c.options.openInPlace) } else { reader.openLast() }
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if let c = contexts.first { reader.open(c.url, inPlace: c.options.openInPlace) }
  }

  func sceneDidEnterBackground(_ scene: UIScene) { reader.savePlace() }

  #if DEBUG
  /// For the UI tests. `-demo` starts afresh and opens a generated PDF as a copy handed over (the Mail path); with
  /// `-turned` it then goes to page 2, with `-zoom` it zooms in twice; `-locked` makes it need the password "margin". `-gone` deletes the last PDF's
  /// own copy before it is reopened.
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
    let url = fm.temporaryDirectory.appendingPathComponent("Demo.pdf")
    try? ReaderController.demoData(password: args.contains("-locked") ? "margin" : nil).write(to: url)
    reader.open(url, inPlace: false)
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
