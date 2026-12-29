import XCTest

/// Highlights and handwriting. The Pencil cannot be driven by XCUITest: these check the tools, the stored annotations
/// and what a finger does. Debug probes: `tool` ("<tool> <colour>").
final class AnnotationTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  func tool() -> String { String(app.staticTexts["tool"].label.split(separator: " ").first ?? "") }

  func pick(_ name: String) {
    app.buttons["Tools"].tap()
    let item = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + " (")).firstMatch   // "Pen (D)"
    XCTAssertTrue(item.waitForExistence(timeout: 3))
    item.tap()
    sleep(1)
  }

  func testToolStripSwitches() {
    app.launchArguments = ["-demo"]
    app.launch()
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertEqual(tool(), "ask")
    for (name, raw) in [("Pen", "pen"), ("Highlight", "highlight"), ("Eraser", "eraser"), ("Ask Box", "ask")] {
      pick(name)
      XCTAssertEqual(tool(), raw)
    }
    pick("Pen")
    app.buttons["Box"].tap()   // Box goes back to the Ask tool
    XCTAssertEqual(tool(), "ask")
  }

  /// A tap on a question's box opens it in every tool, Pen included (asked for by the person: a box took no touches in
  /// Pen and Eraser before, so it could not be opened from the page).
  func testTapOpensMarkInEveryTool() {
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["marks"].waitForExistence(timeout: 5))
    sleep(2)
    /// page 1's mark, around the red square (the page moves when the bars do, at the very top of the document)
    func square() -> XCUICoordinate {
      let n = app.staticTexts["marks"].label.split(separator: "\n").map { $0.split(separator: " ").prefix(4).compactMap { Double($0) } }
        .first { abs($0[2] / $0[3] - 1) < 0.1 }!
      return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: n[0] + n[2] / 2, dy: n[1] + n[3] / 2))
    }
    pick("Pen")
    square().tap()
    sleep(2)
    XCTAssertTrue(app.staticTexts["marks"].label.contains("open"))
  }

}

/// Highlights made from a selection (Ask Claude's menu has "Highlight" too). Probe `highlights`: one line per highlighted
/// line on screen, "x y w h colour page".
final class HighlightTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  func shades() -> [(frame: CGRect, color: String, page: Int)] {
    app.staticTexts["highlights"].label.split(separator: "\n").map { line in
      let p = line.split(separator: " ")
      let n = p.prefix(4).compactMap { Double($0) }
      return (CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), String(p[4]), Int(p[5])!)
    }
  }

  func launch(_ args: [String]) {
    app.launchArguments = ["-demo"] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["highlights"].waitForExistence(timeout: 5))
    sleep(2)
  }

  /// Out of the app and back in without `-demo` (which starts afresh): only what was saved shows.
  func relaunch() {
    app.terminate()
    app.launchArguments = ["-library"]
    app.launch()
    app.staticTexts["Demo"].tap()
    XCTAssertTrue(app.staticTexts["highlights"].waitForExistence(timeout: 5))
    sleep(2)
  }

  func highlightWord() {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.16)).press(forDuration: 1.0)   // a word on page 1
    let item = app.menuItems["Highlight"].firstMatch.exists ? app.menuItems["Highlight"].firstMatch : app.buttons["Highlight"].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 3))
    item.tap()
    sleep(1)
  }

  func testHighlightFromSelection() {
    launch([])
    highlightWord()
    let s = shades()
    XCTAssertEqual(s.count, 1)
    XCTAssertEqual(s[0].color, "yellow")
    XCTAssertEqual(s[0].frame.midY, app.frame.height * 0.16, accuracy: 20)   // on the word pressed
    XCTAssertEqual(s[0].frame.midX, app.frame.width * 0.3, accuracy: 40)
    relaunch()
    XCTAssertEqual(shades().count, 1)
  }

  func testTapHighlightRecoloursAndDeletes() {
    launch([])
    highlightWord()
    let f = shades()[0].frame
    let at = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
    at.tap()
    XCTAssertTrue(app.buttons["Pink"].waitForExistence(timeout: 3))
    app.buttons["Pink"].tap()
    sleep(1)
    XCTAssertEqual(shades().map(\.color), ["pink"])
    at.tap()
    XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3))
    app.buttons["Delete"].tap()
    sleep(1)
    XCTAssertEqual(shades().count, 0)
    relaunch()
    XCTAssertEqual(shades().count, 0)
  }

  /// S, then a drag over a line of text: a line through it in the pen's colour, saved; a tap offers colours and Delete.
  func testStrikethrough() {
    launch(["-fingerPencil"])
    app.typeKey("s", modifierFlags: [])
    sleep(1)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.16))
      .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.16)))
    sleep(2)
    func label() -> String { app.staticTexts["highlights"].label }
    XCTAssertTrue(label().hasSuffix("blue 0 strike"), label())
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "strike"; a.lifetime = .keepAlways; add(a)
    app.buttons["squeeze"].tap()
    sleep(1)
    let p = XCTAttachment(screenshot: app.screenshot()); p.name = "palette"; p.lifetime = .keepAlways; add(p)
    relaunch()
    XCTAssertTrue(label().hasSuffix("blue 0 strike"), label())
    let f = shades()[0].frame
    app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
    XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3))
    app.buttons["Delete"].tap()
    sleep(1)
    XCTAssertEqual(shades().count, 0)
  }

  /// `-spanning` highlights from page 1's start into page 2 (turned): one highlight on each page, every line of page 1.
  func testHighlightSpanningPages() {
    launch(["-spanning"])
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "spanning"; a.lifetime = .keepAlways; add(a)
    let s = shades()
    XCTAssertGreaterThanOrEqual(s.filter { $0.page == 0 }.count, 3, "\(s)")
    XCTAssertEqual(Set(s.map(\.color)), ["green"])
    app.terminate()
    launch(["-spanning", "-turned"])
    let turned = shades().filter { $0.page == 1 }
    XCTAssertEqual(turned.count, 1, "\(shades())")
    XCTAssertGreaterThan(turned[0].frame.height, turned[0].frame.width * 3)   // the line runs down the turned page
  }

  /// With the Highlight tool a finger still scrolls, and highlights nothing (only the Pencil and the Mac's mouse do).
  func testFingerDragWithHighlightToolScrolls() {
    launch([])
    app.buttons["Tools"].tap()
    app.buttons["Highlight (H)"].firstMatch.tap()
    sleep(1)
    let place = app.staticTexts["place"].label
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
    sleep(2)
    XCTAssertNotEqual(app.staticTexts["place"].label, place)
    XCTAssertEqual(shades().count, 0)
  }

  /// Zoomed in twice, a highlight is twice as wide.
  func testHighlightFollowsZoom() {
    launch(["-spanning"])
    let fit = shades().filter { $0.page == 0 }.map(\.frame.width).max()!
    app.terminate()
    launch(["-spanning", "-zoom"])
    let zoomed = shades().filter { $0.page == 0 }.map(\.frame.width).max()!
    XCTAssertEqual(zoomed / fit, 2, accuracy: 0.1)
  }
}

/// Handwriting (`-ink`: one stroke saved on page 1 and one on page 2). Probe `ink`: one line per page shown with
/// strokes, "page strokes".
final class InkTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  func ink() -> [Int: Int] {
    var d: [Int: Int] = [:]
    for line in app.staticTexts["ink"].label.split(separator: "\n") {
      let p = line.split(separator: " ").compactMap { Int($0) }
      d[p[0]] = p[1]
    }
    return d
  }

  func launch(_ args: [String]) {
    app.launchArguments = ["-demo", "-ink"] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["ink"].waitForExistence(timeout: 5))
    sleep(3)
  }

  func drag() {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
    sleep(2)
  }

  func testSeededInkShows() {
    launch([])
    XCTAssertEqual(ink()[0], 1)
    app.terminate()
    launch(["-zoom"])
    XCTAssertEqual(ink()[0], 1)
    let z = XCTAttachment(screenshot: app.screenshot()); z.name = "zoomed ink"; z.lifetime = .keepAlways; add(z)
    app.terminate()
    launch(["-turned"])
    XCTAssertEqual(ink()[1], 1)
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "turned ink"; a.lifetime = .keepAlways; add(a)
  }

  func testFingerScrollsInPenTool() {
    launch([])
    app.buttons["Tools"].tap()
    app.buttons["Pen (D)"].firstMatch.tap()
    sleep(1)
    let place = app.staticTexts["place"].label
    drag()
    XCTAssertNotEqual(app.staticTexts["place"].label, place)
    XCTAssertEqual(ink()[0] ?? 1, 1)   // page 1 may have scrolled away; if it shows, its one stroke only
  }

  /// With the Ask tool the canvas takes no touches: a drag scrolls and a tap hides the bars.
  func testToolsOffLeavesCanvasInactive() {
    launch([])
    let place = app.staticTexts["place"].label
    drag()
    XCTAssertNotEqual(app.staticTexts["place"].label, place)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    XCTAssertFalse(app.navigationBars.firstMatch.waitForExistence(timeout: 2))
  }

  /// `-clearink` erases page 1's ink as the eraser would; the emptied page is saved and stays empty after a relaunch.
  func testEraseAllClearsAndPersists() {
    launch(["-clearink"])
    sleep(2)   // the save waits 1 s after the last change
    XCTAssertNil(ink()[0])
    app.terminate()
    app.launchArguments = ["-library"]
    app.launch()
    app.staticTexts["Demo"].tap()
    XCTAssertTrue(app.staticTexts["ink"].waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertNil(ink()[0])
  }
}
