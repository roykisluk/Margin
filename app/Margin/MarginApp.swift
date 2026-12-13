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
    if let url = options.urlContexts.first?.url { reader.open(url) }
    reader.folderTest(silent: true)   // Task 1, check 1: does the folder survive restarts and reinstalls?
    #if DEBUG
    if CommandLine.arguments.contains("-demo") {
      let doc = ReaderController.demoDocument()
      reader.show(doc, title: "Demo")
      if CommandLine.arguments.contains("-turned") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.reader.pdfView.go(to: doc.page(at: 1)!) }   // after layout
      }
    }
    #endif
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if let url = contexts.first?.url { reader.open(url) }
  }
}
