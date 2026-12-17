import XCTest

/// The line guide: Tools > Line Guide sets its look and how it moves. Its Debug label is the band, "x y w h".
final class LineGuideTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-demo"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    sleep(2)
  }

  func pick(_ name: String) {
    app.buttons["Tools"].tap()
    app.buttons["Line Guide"].firstMatch.tap()
    let item = app.buttons[name].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 3))
    item.tap()
    sleep(1)
  }

  var guide: XCUIElement { app.otherElements["lineGuide"] }
  func band() -> [Double] { guide.label.split(separator: " ").compactMap { Double($0) } }

  func testDragScrollAndOff() {
    XCTAssertFalse(guide.exists)
    pick("Ruler")
    XCTAssertTrue(guide.waitForExistence(timeout: 3))
    let b0 = band()
    XCTAssertEqual(b0.count, 4)
    // a drag on the band moves it down, and does not scroll the page
    let place = app.staticTexts["place"].label
    let origin = app.coordinate(withNormalizedOffset: .zero)
    origin.withOffset(CGVector(dx: b0[0] + b0[2] / 2, dy: b0[1] + b0[3] / 2))
      .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: b0[0] + b0[2] / 2, dy: b0[1] + 200)))
    sleep(1)
    let b1 = band()
    XCTAssertGreaterThan(b1[1], b0[1] + 150)
    XCTAssertEqual(app.staticTexts["place"].label, place)
    // a finger scroll elsewhere moves the page, and the band with it
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.75)))
    sleep(2)
    XCTAssertNotEqual(app.staticTexts["place"].label, place)
    XCTAssertLessThan(band()[1], b1[1] - 20)
    pick("Dim Around Line")
    XCTAssertTrue(guide.exists)
    pick("Off")
    XCTAssertFalse(guide.exists)
  }
}
