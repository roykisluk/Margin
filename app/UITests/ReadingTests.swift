import XCTest

/// Opening, the place kept across launches, the bars, a locked PDF, a PDF that is gone. Runs on the `-demo` PDF,
/// which the app opens as a copy handed over (the Mail path) after starting afresh.
final class ReadingTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  func launch(_ args: [String]) {
    app.launchArguments = args
    app.launch()
  }

  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  /// "page y scale", once the PDF is shown and has settled.
  func place() -> String {
    let p = app.staticTexts["place"]
    XCTAssertTrue(p.waitForExistence(timeout: 5))
    sleep(2)
    return p.label
  }

  func testRelaunchKeepsPlace() {
    launch(["-demo"])
    XCTAssertEqual(place(), "0 0 0.00")   // a new PDF opens at its top
    app.swipeUp(velocity: .slow)
    app.swipeUp(velocity: .slow)
    let before = place()
    XCTAssertFalse(before.hasPrefix("0 "), before)
    shot("before")
    app.terminate()
    launch([])   // the app starts on the PDF opened last, at its place
    XCTAssertTrue(app.navigationBars["Demo"].waitForExistence(timeout: 5))
    XCTAssertEqual(place(), before)
    shot("after relaunch")
  }

  /// A long PDF stays where it opened, also after the Pages strip was left open (the strip, tied to the PDF while
  /// hidden, sent it several pages on).
  func testLongPDFStaysPut() {
    launch(["-demo", "-long"])
    XCTAssertEqual(place(), "0 0 0.00")
    app.buttons["Pages"].tap()
    let before = place()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.staticTexts["Demo"].tap()
    XCTAssertEqual(place(), before)
  }

  func testRelaunchKeepsZoom() {
    launch(["-demo", "-zoom"])
    let before = place()
    shot("zoomed")
    XCTAssertFalse(before.hasSuffix(" 0.00"), before)
    app.terminate()
    launch([])   // straight back into the PDF opened last
    XCTAssertEqual(place(), before)
  }

  func testKeysZoom() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo"]
    app.launch()
    let place = app.staticTexts["place"]   // "page y scale", scale 0 at fit width
    XCTAssertTrue(place.waitForExistence(timeout: 5))
    sleep(2)
    func press(_ k: String) -> Double { app.typeKey(k, modifierFlags: .command); sleep(2); return Double(place.label.split(separator: " ").last!)! }
    XCTAssertTrue(place.label.hasSuffix(" 0.00"), place.label)
    let one = press("="), two = press("+")
    XCTAssertGreaterThan(one, 0)
    XCTAssertEqual(two / one, 1.25, accuracy: 0.02)
    XCTAssertTrue(place.label.hasPrefix("0 "), place.label)   // still on page 1
    XCTAssertEqual(press("-"), one, accuracy: 0.02)
    XCTAssertEqual(press("0"), 0)
  }

  /// The bars hidden and shown at the end of a zoomed document, where the offset kept for them is no whole pixel: it closed the app.
  func testBarsAtTheEndOfAZoomedPage() {
    launch(["-demo"])
    _ = place()
    for _ in 0..<4 {
      app.typeKey("=", modifierFlags: .command)
      sleep(1)
      for _ in 0..<4 { app.swipeUp(velocity: .fast) }
      sleep(1)
      for _ in 0..<2 {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground, place())
      }
    }
    XCTAssertTrue(place().hasPrefix("2 "), place())
  }

  func testTapTogglesBars() {
    launch(["-demo"])
    _ = place()
    let box = app.buttons["Box"]
    XCTAssertTrue(box.isHittable)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
    XCTAssertTrue(box.waitForNonExistence(timeout: 3) || !box.isHittable)
    shot("bars hidden")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
    XCTAssertTrue(box.waitForExistence(timeout: 3))
    XCTAssertTrue(box.isHittable)
  }

  /// PDFKit's double tap zooms; it must not also hide the bars.
  func testDoubleTapKeepsBars() {
    launch(["-demo"])
    _ = place()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).doubleTap()
    sleep(1)
    shot("double tap")
    XCTAssertTrue(app.buttons["Box"].isHittable)
  }

  func testTapThatClearsSelectionKeepsBars() {
    launch(["-demo"])
    _ = place()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.16)).press(forDuration: 1.0)   // selects a word
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
    sleep(1)
    XCTAssertTrue(app.buttons["Box"].isHittable)
  }

  func testLockedAsksPassword() {
    launch(["-demo", "-locked"])
    let field = app.secureTextFields["password"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    shot("password")
    field.tap()
    field.typeText("margin")
    app.alerts.buttons["Open"].tap()
    let p = place()
    XCTAssertTrue(p.hasPrefix("0 "), p)
    shot("unlocked")
  }

  func testGoneFileSaysSo() {
    launch(["-demo"])
    _ = place()
    app.terminate()
    launch(["-gone", "-library"])
    app.staticTexts["Demo"].tap()
    XCTAssertTrue(app.alerts["Demo was moved or deleted"].waitForExistence(timeout: 5))
    shot("gone")
  }
}
