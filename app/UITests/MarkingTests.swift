import XCTest

/// Drives the reader on a generated PDF (`-demo`): three pages, a red square in the middle of each, page 2 turned.
final class MarkingTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchArguments = ["-demo"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
  }

  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
    app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
  }

  func testAskFromSelectionMenu() {
    at(0.3, 0.16).press(forDuration: 1.0)   // a word in the first line of page 1
    shot("menu")
    let ask = app.menuItems["Ask Claude"].firstMatch.exists ? app.menuItems["Ask Claude"].firstMatch : app.buttons["Ask Claude"].firstMatch
    XCTAssertTrue(ask.waitForExistence(timeout: 3))
    ask.tap()
    let q = app.staticTexts["question"]
    XCTAssertTrue(q.waitForExistence(timeout: 3))
    shot("asked from selection")
    XCTAssertTrue(q.label.hasPrefix("Page 1"), q.label)
  }

  /// A real question through the relay (MARGIN_RELAY); uses the subscription a little.
  func testAskThroughRelay() {
    at(0.3, 0.16).press(forDuration: 1.0)
    let ask = app.menuItems["Ask Claude"].firstMatch.exists ? app.menuItems["Ask Claude"].firstMatch : app.buttons["Ask Claude"].firstMatch
    XCTAssertTrue(ask.waitForExistence(timeout: 3))
    ask.tap()
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 3))
    field.tap()
    field.typeText("What is rho here, in one sentence?")
    app.buttons["Ask Claude"].tap()
    let answer = app.textViews["answer"]
    let done = NSPredicate { _, _ in
      let v = answer.value as? String ?? ""
      return v.count > 20 && !v.hasSuffix("…")
    }
    wait(for: [expectation(for: done, evaluatedWith: nil)], timeout: 90)
    sleep(3)   // let the rest stream in
    shot("answer")
    let v = answer.value as? String ?? ""
    XCTAssertFalse(v.contains("(AskError") || v.contains("No relay"), v)
    XCTAssertTrue(v.contains("rho"), v)   // its wording varies ("discount rate", "rate of time preference")
  }
}

final class BoxTests: XCTestCase {
  func run(_ args: [String], from a: CGVector, to b: CGVector) -> (XCUIApplication, String) {
    let app = XCUIApplication()
    app.launchArguments = ["-demo"] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))   // the PDF is shown
    app.buttons["Box"].tap()
    let start = app.coordinate(withNormalizedOffset: a)
    start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: b))
    let q = app.staticTexts["question"]
    XCTAssertTrue(q.waitForExistence(timeout: 3))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "box \(args)"
    shot.lifetime = .keepAlways
    add(shot)
    return (app, q.label)
  }

  /// The red square sits at the centre of the page as shown, so a box drawn around it is centred there too.
  func assertCentred(_ label: String) {
    let n = label.split(separator: "\n")[0].split(separator: " ").compactMap { Double($0) }   // page, x, y, w, h
    XCTAssertEqual(n.count, 5, label)
    XCTAssertEqual(n[1] + n[3] / 2, 0.5, accuracy: 0.03, label)
    XCTAssertEqual(n[2] + n[4] / 2, 0.5, accuracy: 0.03, label)
  }

  /// The box around page 1's red square (page centre, 100 pt square on a 612 x 792 page).
  func testBoxOnPage() {
    let (_, label) = run([], from: CGVector(dx: 0.42, dy: 0.36), to: CGVector(dx: 0.58, dy: 0.475))
    XCTAssertTrue(label.hasPrefix("Page 1 ·"), label)
    assertCentred(label)
  }

  /// The same on page 2, which is turned: the square is still at the centre of the page as shown.
  func testBoxOnTurnedPage() {
    let (_, label) = run(["-turned"], from: CGVector(dx: 0.3, dy: 0.15), to: CGVector(dx: 0.7, dy: 0.5))
    XCTAssertTrue(label.hasPrefix("Page 2 ·"), label)
    assertCentred(label)
  }

  /// A slip (under 8 points) asks nothing and leaves Box on.
  func testSlip() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))   // the PDF is shown
    app.buttons["Box"].tap()
    let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    a.press(forDuration: 0.05, thenDragTo: a.withOffset(CGVector(dx: 30, dy: 4)))
    XCTAssertFalse(app.staticTexts["question"].waitForExistence(timeout: 1.5))
    XCTAssertTrue(app.buttons["Box"].isSelected)
  }
}
