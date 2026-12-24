import XCTest

/// Switching tools, with `-fingerPencil` (Debug): a finger works as the Pencil, so each tool can be driven after each
/// switch. The Pencil's double tap and squeeze are emulated by the Debug buttons `eraserTap`, `previousTap`, `squeeze`.
final class ToolSwitchTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-demo", "-fingerPencil"]
    app.launch()
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 5))
    sleep(2)
  }

  func tool() -> String { String(app.staticTexts["tool"].label.split(separator: " ").first ?? "") }
  func count(_ probe: String) -> Int { app.staticTexts[probe].label.split(separator: "\n").count }
  func strokes() -> Int {
    app.staticTexts["ink"].label.split(separator: "\n").map { Int($0.split(separator: " ")[1])! }.reduce(0, +)
  }

  func pick(_ name: String) {
    app.buttons["Tools"].tap()
    let item = app.buttons[name].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 3))
    item.tap()
    sleep(1)
  }

  func drag(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
    app.coordinate(withNormalizedOffset: CGVector(dx: x0, dy: y0))
      .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x1, dy: y1)))
    sleep(2)
  }

  /// Strokes stay on the page after the pen lifts, and are saved: they are there again when the PDF is opened again.
  func testStrokesStay() {
    pick("Pen")
    drag(0.2, 0.55, 0.5, 0.55)
    drag(0.2, 0.6, 0.5, 0.62)
    XCTAssertEqual(strokes(), 2)
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].firstMatch.tap()
    let e = expectation(for: NSPredicate(format: "label == '0 2'"), evaluatedWith: app.staticTexts["ink"])
    wait(for: [e], timeout: 10)
  }

  /// Each tool does its own thing after a switch from each of the others, and nothing of the tool before.
  func testEachToolWorksAfterSwitching() {
    pick("Highlight")
    drag(0.15, 0.16, 0.45, 0.16)   // along page 1's first lines of text
    XCTAssertEqual(count("highlights") > 0, true, "Highlight after Ask")
    let shades = count("highlights")
    pick("Pen")
    drag(0.2, 0.55, 0.5, 0.55)
    XCTAssertEqual(strokes(), 1, "Pen after Highlight")
    XCTAssertEqual(count("highlights"), shades)
    pick("Eraser")
    drag(0.35, 0.5, 0.35, 0.6)   // across the stroke
    XCTAssertEqual(strokes(), 0, "Eraser after Pen")
    pick("Highlight")
    drag(0.15, 0.22, 0.45, 0.22)
    XCTAssertGreaterThan(count("highlights"), shades, "Highlight after Eraser")
    XCTAssertEqual(strokes(), 0)
    pick("Pen")
    pick("Ask Box")
    drag(0.6, 0.4, 0.8, 0.5)
    XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 3), "Ask after Pen: a box opens a question")
    XCTAssertEqual(strokes(), 0)
  }

  /// The laser shows and leaves nothing behind; the Pen works after it.
  func testLaser() {
    pick("Laser")
    XCTAssertEqual(tool(), "laser")
    drag(0.15, 0.16, 0.45, 0.4)
    XCTAssertGreaterThan(Int(app.staticTexts["laser"].label) ?? 0, 2)
    XCTAssertEqual(count("highlights"), 0)
    XCTAssertEqual(strokes(), 0)
    XCTAssertFalse(app.staticTexts["question"].exists)
    pick("Pen")
    drag(0.2, 0.55, 0.5, 0.55)
    XCTAssertEqual(strokes(), 1, "Pen after Laser")
  }

  func testDoubleTapAndSqueeze() {
    app.buttons["eraserTap"].tap()
    XCTAssertEqual(tool(), "eraser")
    app.buttons["eraserTap"].tap()
    XCTAssertEqual(tool(), "ask")
    pick("Highlight")
    pick("Pen")
    app.buttons["previousTap"].tap()
    XCTAssertEqual(tool(), "highlight")
    app.buttons["previousTap"].tap()
    XCTAssertEqual(tool(), "pen")

    app.buttons["squeeze"].tap()
    let eraser = app.popovers.buttons["Eraser"]
    XCTAssertTrue(eraser.waitForExistence(timeout: 3))
    XCTAssertTrue(app.popovers.buttons["Pen"].isSelected)
    app.popovers.buttons["Green"].tap()
    XCTAssertTrue(app.staticTexts["tool"].label.hasSuffix("green"))
    app.popovers.buttons["Ruler"].tap()
    XCTAssertTrue(app.otherElements["lineGuide"].waitForExistence(timeout: 3))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "palette"
    shot.lifetime = .keepAlways
    add(shot)
    eraser.tap()
    sleep(1)
    XCTAssertEqual(tool(), "eraser")
    XCTAssertFalse(app.popovers.firstMatch.exists)
  }
}
