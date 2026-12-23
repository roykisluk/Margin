import XCTest

/// Live slides on a stand-in folder (`-live`): nearly invisible buttons do what the plugin and Claude would.
final class LiveTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String] = []) {
    app.launchArguments = ["-demo", "-stub", "-live"] + args
    app.launch()
    XCTAssertTrue(app.buttons["build"].waitForExistence(timeout: 10))
  }

  func wait(_ id: String, _ format: String, _ value: String, _ seconds: TimeInterval = 10) {
    let e = expectation(for: NSPredicate(format: "label \(format) %@", value), evaluatedWith: app.staticTexts[id])
    wait(for: [e], timeout: seconds)
  }

  /// "page y scale", from page 0.
  func place() -> [Double] { app.staticTexts["place"].label.split(separator: " ").compactMap { Double($0) } }

  /// A build with a page put in front: the same page stays in view, as far down and as large.
  func testBuildKeepsPlace() {
    launch(["-turned", "-zoom"])
    wait("place", "BEGINSWITH", "1 ")
    sleep(2)   // the zoom comes a second after the start, and the place is written a moment after it
    let before = place()
    XCTAssertGreaterThan(before[2], 0)
    app.buttons["build"].tap()
    wait("place", "BEGINSWITH", "2 ")
    sleep(1)
    let after = place()
    XCTAssertEqual(after[1], before[1], accuracy: 2)
    XCTAssertEqual(after[2], before[2], accuracy: 0.01)
  }

  func testQuietSession() {
    launch()
    XCTAssertFalse(app.staticTexts["edit"].exists)
    app.buttons["quiet"].tap()
    wait("edit", "==", "Claude is not listening. Marks wait here.", 15)
  }

  func testListed() {
    launch()
    app.navigationBars.buttons["Library"].tap()
    let edit = app.navigationBars.buttons["Edit a Document"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    let live = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'talk'")).firstMatch
    let relays = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'labor'")).firstMatch
    XCTAssertTrue(live.waitForExistence(timeout: 5))
    XCTAssertTrue(relays.waitForExistence(timeout: 5))
    XCTAssertLessThan(live.frame.minY, relays.frame.minY)
    live.tap()
    wait("place", "BEGINSWITH", "0 ")
  }
}
