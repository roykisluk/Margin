import UIKit
import WebKit
import MarginCore

/// One question's chat, drawn by tree.js in a web view (`panel.html`, loaded once and kept). Everything loads from the
/// app: any other load is blocked, and a link opens in the browser. What the page asks for comes to `onMessage`.
final class ChatPanel: UIViewController, WKNavigationDelegate {
  let web: WKWebView
  var onMessage: ([String: Any]) -> Void = { _ in }
  /// The chat's background (`--card` in panel.html), and the column's.
  static let ground = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 25 / 255, green: 26 / 255, blue: 27 / 255, alpha: 1)
                                                               : UIColor(red: 250 / 255, green: 250 / 255, blue: 253 / 255, alpha: 1) }
  private var ready = false
  private var waiting: [(String, String)] = []   // calls made before the page loaded

  /// The handler the page posts to. WebKit keeps it strongly, so it holds the panel weakly.
  private final class Relay: NSObject, WKScriptMessageHandler {
    weak var panel: ChatPanel?
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
      if let body = m.body as? [String: Any] { panel?.onMessage(body) }
    }
  }

  init() {
    let config = WKWebViewConfiguration(), relay = Relay()
    config.userContentController.add(relay, name: "margin")
    web = WKWebView(frame: .zero, configuration: config)
    super.init(nibName: nil, bundle: nil)
    relay.panel = self
  }

  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = Self.ground
    web.isOpaque = false
    web.backgroundColor = Self.ground
    web.navigationDelegate = self
    web.frame = view.bounds
    web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(web)
    #if DEBUG
    view.addSubview(probe)
    #endif
    let blockAll = """
    [{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
     {"trigger": {"url-filter": "^file:"}, "action": {"type": "ignore-previous-rules"}}]
    """
    WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "margin-panel", encodedContentRuleList: blockAll) { [weak self] list, _ in
      guard let self, let res = Bundle.main.resourceURL else { return }
      if let list { web.configuration.userContentController.add(list) }
      web.loadFileURL(res.appendingPathComponent("panel.html"), allowingReadAccessTo: res)
    }
  }

  /// Calls `panel.<fn>(arg)` in the page; `arg` goes as JSON text, so nothing in an answer can break the script.
  func call<T: Encodable>(_ fn: String, _ arg: T) {
    let json = String(decoding: try! JSONEncoder().encode(arg), as: UTF8.self)
    guard ready else { return waiting.append((fn, json)) }
    web.callAsyncJavaScript("panel[fn](JSON.parse(arg))", arguments: ["fn": fn, "arg": json], in: nil, in: .page)
  }

  /// The ask box gets the keys.
  func takeKeys() {
    web.becomeFirstResponder()
    call("type", true)
  }

  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    ready = true
    for (fn, json) in waiting { web.callAsyncJavaScript("panel[fn](JSON.parse(arg))", arguments: ["fn": fn, "arg": json], in: nil, in: .page) }
    waiting = []
  }

  /// Only the panel itself loads here; a link goes to the browser.
  func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if a.navigationType == .linkActivated, let url = a.request.url, ["http", "https", "mailto"].contains(url.scheme ?? "") {
      UIApplication.shared.open(url)
      return decisionHandler(.cancel)
    }
    decisionHandler(a.request.url?.isFileURL == true && a.navigationType == .other ? .allow : .cancel)
  }

  #if DEBUG
  /// For the UI tests: the question's page and box ("Page p · x y w h") and its marked text, as the old sheet showed.
  let probe: UILabel = {
    let l = UILabel(frame: CGRect(x: 0, y: 60, width: 200, height: 20))
    l.alpha = 0.02
    l.numberOfLines = 3
    l.accessibilityIdentifier = "question"
    return l
  }()
  #endif
}
