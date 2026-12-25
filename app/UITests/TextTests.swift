import XCTest

/// Text boxes (T). Probe `texts`: one line per text on screen, "page x y w h text" in the view's points. The field one is typed in
/// is `textBox`.
final class TextTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String]) {
    app.launchArguments = args
    app.launch()
  }

  var field: XCUIElement { app.textViews["textBox"] }
  func texts() -> [(frame: CGRect, text: String)] {
    app.staticTexts["texts"].label.split(separator: "\n").map {
      let p = $0.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: false).map(String.init), n = p[1...4].map { Double($0)! }
      return (CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), p[5])
    }
  }
  func waitForTexts(_ all: [String], file: StaticString = #filePath, line: UInt = #line) {
    for _ in 0..<20 where texts().map(\.text) != all { usleep(250_000) }
    XCTAssertEqual(texts().map(\.text), all, file: file, line: line)
  }
  func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
  func at(_ p: CGPoint) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)) }
  func pick(_ letter: String, _ tool: String) {
    app.typeKey(letter, modifierFlags: [])
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH %@", tool), evaluatedWith: app.staticTexts["tool"])], timeout: 5)
  }

  func start(_ args: [String] = []) {
    launch(["-demo"] + args)
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 10))
    sleep(2)
    pick("t", "text")
  }

  func write(_ s: String, _ x: Double, _ y: Double) {
    at(x, y).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.typeText(s)
  }

  /// T, a tap, some words with every letter that picks a tool, a tap elsewhere; the text is there after a relaunch.
  func testTypedTextStays() {
    start()
    write("bad hacks take look", 0.3, 0.6)
    XCTAssertEqual(app.staticTexts["liveTool"].label, "none")
    XCTAssertTrue(app.staticTexts["tool"].label.hasPrefix("text"))
    at(0.7, 0.3).tap()   // above the keyboard; it only ends it: no second box
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    waitForTexts(["bad hacks take look"])
    let size = app.frame.size, f = texts()[0].frame
    XCTAssertEqual(f.minX, size.width * 0.3, accuracy: 3)
    XCTAssertEqual(f.midY, size.height * 0.6, accuracy: 6)
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "text"; a.lifetime = .keepAlways; add(a)

    app.terminate()
    launch(["-library"])
    app.staticTexts["Demo"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["texts"].waitForExistence(timeout: 10))
    waitForTexts(["bad hacks take look"])
  }

  /// A tap opens it again; a drag moves it; Undo takes back each step; the Eraser takes it whole; left empty it is gone.
  func testEditMoveUndoErase() {
    start()
    at(0.4, 0.75).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    app.buttons["esc"].tap()   // nothing typed: nothing left
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    waitForTexts([])

    write("wage", 0.3, 0.6)
    app.buttons["esc"].tap()
    waitForTexts(["wage"])
    var f = texts()[0].frame
    at(CGPoint(x: f.maxX - 2, y: f.midY)).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "wage")
    field.typeText("s")
    app.buttons["esc"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    XCTAssertEqual(texts()[0].text.count, 5)

    f = texts()[0].frame
    at(CGPoint(x: f.midX, y: f.midY)).press(forDuration: 0.1, thenDragTo: at(CGPoint(x: f.midX + 150, y: f.midY + 60)))
    sleep(1)
    XCTAssertEqual(texts()[0].frame.minX, f.minX + 150, accuracy: 4)
    XCTAssertEqual(texts()[0].frame.minY, f.minY + 60, accuracy: 4)
    let undo = app.navigationBars.buttons["Undo"]
    undo.tap(); sleep(1)
    XCTAssertEqual(texts()[0].frame.minX, f.minX, accuracy: 2)
    undo.tap()
    waitForTexts(["wage"])

    pick("e", "eraser")
    f = texts()[0].frame
    at(CGPoint(x: f.midX, y: f.midY)).tap()
    waitForTexts([])
    undo.tap()
    waitForTexts(["wage"])
    undo.tap()
    waitForTexts([])
  }

  /// Hebrew runs to the left from where it was started, also on a turned page.
  func testHebrew() {
    start(["-turned"])
    write("שכר שווה", 0.6, 0.5)
    at(0.3, 0.3).tap()
    waitForTexts(["שכר שווה"])
    let f = texts()[0].frame
    XCTAssertEqual(f.maxX, app.frame.width * 0.6, accuracy: 3)
    XCTAssertGreaterThan(f.width, f.height)   // upright
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "hebrew"; a.lifetime = .keepAlways; add(a)
  }

  /// In the usual tool a tap on a text opens it too; a tap beside it still hides the bars.
  func testTapInTheUsualTool() {
    start()
    write("note", 0.3, 0.6)
    app.buttons["esc"].tap()
    waitForTexts(["note"])
    app.buttons["esc"].tap()
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH 'ask'"), evaluatedWith: app.staticTexts["tool"])], timeout: 5)
    let f = texts()[0].frame
    at(CGPoint(x: f.midX, y: f.midY)).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    app.buttons["esc"].tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    at(0.6, 0.8).tap()
    XCTAssertTrue(app.navigationBars.buttons["Undo"].waitForNonExistence(timeout: 5))
  }

  /// Started low on the page, the text comes up above the keyboard, and goes where it was started.
  func testKeyboardDoesNotCoverIt() {
    start()
    at(0.3, 0.9).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    let keys = app.keyboards.firstMatch
    XCTAssertTrue(keys.waitForExistence(timeout: 5))
    sleep(1)
    XCTAssertLessThan(field.frame.maxY, keys.frame.minY)
    field.typeText("low")
    app.buttons["esc"].tap()
    waitForTexts(["low"])
    XCTAssertEqual(texts()[0].frame.minX, app.frame.width * 0.3, accuracy: 3)
  }
}
