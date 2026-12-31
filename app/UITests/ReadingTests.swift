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

  /// Slide mode, by Preview's keys: a whole slide in view, one more for each swipe or arrow, kept for slides after a relaunch.
  func testSlideMode() {
    launch(["-demo", "-long", "-mark"])
    XCTAssertEqual(place(), "0 0 0.00")
    let marks = app.staticTexts["marks"]
    sleep(1)
    func press(_ k: String, _ m: XCUIElement.KeyModifierFlags = []) -> String { app.typeKey(k, modifierFlags: m); return place() }
    XCTAssertEqual(press("2", .command), "0 0 0.00")
    XCTAssertEqual(marks.label.split(separator: "\n").count, 1, "only page 1's mark: \(marks.label)")
    shot("slide 1")
    app.swipeUp()
    XCTAssertEqual(place(), "1 0 0.00")
    XCTAssertEqual(marks.label.split(separator: "\n").count, 1, "only page 2's mark: \(marks.label)")
    app.swipeLeft()
    XCTAssertEqual(place(), "2 0 0.00")
    XCTAssertEqual(marks.label, "")
    app.swipeDown()
    XCTAssertEqual(place(), "1 0 0.00")
    XCTAssertEqual(press(XCUIKeyboardKey.rightArrow.rawValue), "2 0 0.00")
    XCTAssertEqual(press(" "), "3 0 0.00")
    XCTAssertEqual(press(XCUIKeyboardKey.upArrow.rawValue), "2 0 0.00")
    XCTAssertTrue(app.buttons["pageNumber"].label.hasPrefix("Page 3 of"))
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertEqual(place(), "2 0 0.00")
    shot("slide 3, landscape")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()   // the bars go
    XCTAssertEqual(place(), "2 0 0.00")
    shot("slide 3, no bars")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    XCUIDevice.shared.orientation = .portrait
    _ = press("=", .command)
    XCTAssertTrue(place().hasPrefix("2 "), place())
    XCTAssertEqual(press("0", .command), "2 0 0.00")
    app.terminate()
    launch([])
    XCTAssertEqual(place(), "2 0 0.00")
    app.swipeUp()
    XCTAssertEqual(place(), "3 0 0.00")
    XCTAssertEqual(press("1", .command), "3 0 0.00")
    app.swipeUp(velocity: .slow)
    XCTAssertNotEqual(place(), "4 0 0.00")
    shot("scrolling again")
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

  /// The page's number follows the page; its menu sets a bookmark, goes to it with a way back, and takes it away. It is there after a relaunch.
  func testPageNumberAndBookmarks() {
    launch(["-demo"])
    let n = app.buttons["pageNumber"]
    XCTAssertTrue(n.waitForExistence(timeout: 5))
    let first = place(), count = n.label.split(separator: " ").last!
    XCTAssertEqual(n.label, "Page 1 of \(count)")
    n.tap()
    app.buttons["Bookmark Page 1"].tap()
    XCTAssertTrue(app.buttons["Page 1 of \(count), bookmarked"].waitForExistence(timeout: 3))
    shot("bookmarked")
    app.swipeUp(velocity: .fast)
    sleep(3)
    XCTAssertTrue(["2", "3"].contains(n.label.split(separator: " ")[1]), n.label)
    XCTAssertFalse(n.label.contains("bookmarked"))
    let there = place()
    n.tap()
    shot("menu")
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Page 1' AND NOT label CONTAINS ' of '")).firstMatch.tap()
    sleep(2)
    XCTAssertEqual(place().prefix(2), first.prefix(2))
    app.buttons["Return"].tap()
    XCTAssertEqual(place().prefix(2), there.prefix(2))
    launch([])
    XCTAssertTrue(n.waitForExistence(timeout: 5))
    sleep(2)
    n.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Page 1' AND NOT label CONTAINS ' of '")).firstMatch.tap()
    XCTAssertTrue(app.buttons["Page 1 of \(count), bookmarked"].waitForExistence(timeout: 5))
    n.tap()
    app.buttons["Remove Bookmark from Page 1"].tap()
    XCTAssertTrue(app.buttons["Page 1 of \(count)"].waitForExistence(timeout: 3))
  }

  /// One finger neither moves nor zooms the page (`-drag none`), a tap still hides the bars, and Tools gives one
  /// finger the page back. Two fingers cannot be tried here: XCUITest has no such drag.
  func testOneFingerLeavesThePage() {
    launch(["-demo", "-drag", "none"])
    let before = place()
    app.swipeUp()
    XCTAssertEqual(place(), before)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).doubleTap()
    XCTAssertEqual(place(), before)
    XCTAssertTrue(app.buttons["Tools"].isHittable)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
    XCTAssertTrue(app.buttons["Tools"].waitForNonExistence(timeout: 3))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
    XCTAssertTrue(app.buttons["Tools"].waitForExistence(timeout: 3))
    app.buttons["Tools"].tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Finger Drag'")).firstMatch.tap()
    shot("finger drag")
    app.buttons["Move the Page Freely"].tap()
    sleep(1)
    app.swipeUp()
    XCTAssertNotEqual(place(), before)
  }

  /// With Finger Drag at Scroll Up and Down, one finger scrolls a zoomed page but never moves it sideways, whichever way the drag began; at
  /// Move the Page Freely the same drag does.
  func testOneFingerOnlyScrolls() {
    func markX() -> Double { sleep(2); return Double(app.staticTexts["marks"].label.split(whereSeparator: \.isWhitespace)[0])! }
    func across() {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        .press(forDuration: 0, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.42)))
    }
    for (drag, moves) in [("scroll", false), ("free", true)] {
      launch(["-demo", "-mark", "-zoom", "-drag", drag])
      let x = markX()
      across()
      XCTAssertEqual(abs(markX() - x) > 20, moves, "\(drag): \(x) to \(markX())")
      if !moves { XCTAssertEqual(markX(), x, accuracy: 1) }
      let y = place()
      app.swipeUp()
      XCTAssertNotEqual(place(), y)
      let after = place()
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).doubleTap()   // off with `-drag`
      XCTAssertEqual(place(), after)
    }
  }
}
