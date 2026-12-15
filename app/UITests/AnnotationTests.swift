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
    let item = app.buttons[name].firstMatch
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
}
