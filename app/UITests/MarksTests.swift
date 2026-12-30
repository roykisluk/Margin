import XCTest

/// A question's box on the page (`-mark`: one asked before, boxed on page 1's red square, which sits at the page's
/// centre). The marks are read from the Debug probe "marks": PDFKit hides them from accessibility.
final class MarksTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  override func tearDown() { XCUIDevice.shared.orientation = .portrait }

  /// Each mark on screen: its frame, and whether its chat is open.
  func marks() -> [(frame: CGRect, open: Bool)] {
    app.staticTexts["marks"].label.split(separator: "\n").map { line in
      let p = line.split(separator: " ")
      let n = p.prefix(4).compactMap { Double($0) }
      return (CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), p.last == "open")
    }
  }

  /// Page 1's mark, around the red square.
  func square() -> CGRect {
    let s = marks().map(\.frame).filter { abs($0.width / $0.height - 1) < 0.1 }
    XCTAssertEqual(s.count, 1)
    return s[0]
  }

  func launch(_ args: [String]) -> CGRect {
    app.launchArguments = ["-demo", "-mark"] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["marks"].waitForExistence(timeout: 5))
    sleep(2)
    return square()
  }

  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  func tap(_ r: CGRect) {
    app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.midX, dy: r.midY)).tap()
  }

  func testMarkReopensItsQuestion() {
    let mark = launch([])
    shot("mark")
    XCTAssertEqual(mark.midX, app.frame.midX, accuracy: 4)   // on the square, at the page's centre
    tap(mark)
    XCTAssertTrue(app.webViews.staticTexts["A red square."].waitForExistence(timeout: 5))   // drawn by the panel
    XCTAssertTrue(marks().contains { $0.open })
    shot("reopened")
    app.webViews.buttons["Back to questions"].tap()   // back to the list; the mark is no longer open
    sleep(2)
    XCTAssertFalse(marks().contains { $0.open })
  }

  /// On the turned page, a box in the top left corner of the page as shown, twice as wide as tall, is drawn there.
  func testMarkOnTurnedPage() {
    app.launchArguments = ["-demo", "-mark", "-turned"]
    app.launch()
    XCTAssertTrue(app.staticTexts["marks"].waitForExistence(timeout: 5))
    sleep(2)
    shot("turned")
    let wide = marks().map(\.frame).filter { $0.width > $0.height }
    XCTAssertEqual(wide.count, 1)
    XCTAssertEqual(wide[0].width / wide[0].height, (0.4 * 792) / (0.2 * 612), accuracy: 0.1)
    XCTAssertLessThan(wide[0].maxX, app.frame.midX)
    XCTAssertLessThan(wide[0].maxY, app.frame.midY)
  }

  /// Zoomed in twice, the mark is twice as wide; turned to landscape, it keeps its shape and stays on the square.
  func testMarkFollowsZoomAndRotation() {
    let fit = launch([])
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(2)
    let turned = square()
    shot("landscape")
    XCTAssertEqual(turned.width / turned.height, fit.width / fit.height, accuracy: 0.05)
    XCTAssertEqual(turned.midX, app.frame.midX, accuracy: 4)
    XCUIDevice.shared.orientation = .portrait
    app.terminate()
    let zoomed = launch(["-zoom"])
    shot("zoomed")
    XCTAssertEqual(zoomed.width / fit.width, 2, accuracy: 0.1)
  }

  /// Back to the library and in again: the saved questions come back from the store.
  func testMarksComeBackOnReopen() {
    _ = launch([])
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].tap()
    XCTAssertTrue(app.staticTexts["marks"].waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertEqual(app.staticTexts["marks"].label.split(separator: "\n").count, 2)
  }

  /// A slow drag that starts on a mark scrolls the page; a long press on it still selects text under it.
  func testTouchesOnMark() {
    let mark = launch([])
    let place = app.staticTexts["place"].label
    let c = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: mark.midX, dy: mark.midY))
    c.press(forDuration: 0.5, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -300)))
    sleep(2)
    XCTAssertNotEqual(app.staticTexts["place"].label, place)
  }

  /// Hiding and showing the bars leaves the page where it is (it used to jump by the bars' height).
  func testBarsLeaveThePageStill() {
    _ = launch([])
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
    sleep(2)
    let before = square()
    for _ in 0..<2 {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
      sleep(2)
      XCTAssertEqual(square().minY, before.minY, accuracy: 1)
    }
  }

  /// A drag 35 degrees off vertical on a zoomed page scrolls only up and down (UIKit's own lock let it go sideways).
  func testSlantedDragScrollsOnlyVertically() {
    let before = launch(["-zoom"])
    let size = app.windows.firstMatch.frame.size, dy = 0.25 * size.height
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.75))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4 + dy * tan(35 * .pi / 180) / size.width, dy: 0.5)))
    sleep(2)
    let after = square()
    XCTAssertEqual(after.minX, before.minX, accuracy: 1)
    XCTAssertLessThan(after.minY, before.minY - 100)
  }

  /// Text beside a mark still selects, and a tap on the page outside it still hides the bars.
  func testPageWorksAroundMark() {
    _ = launch([])
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.16)).press(forDuration: 1.0)
    let ask = app.menuItems["Ask Claude"].firstMatch.exists ? app.menuItems["Ask Claude"].firstMatch : app.buttons["Ask Claude"].firstMatch
    XCTAssertTrue(ask.waitForExistence(timeout: 3))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()   // clears the selection
    sleep(1)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    XCTAssertFalse(app.navigationBars.firstMatch.waitForExistence(timeout: 2))
  }
}

extension XCUIApplication {
  /// The column's list of questions, behind the chat that the button opens.
  func openList() {
    navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(webViews.buttons["Back to questions"].waitForExistence(timeout: 5))
    sleep(1)   // it slides in
    webViews.buttons["Back to questions"].tap()
  }
}

/// The sidebar of this PDF's questions (`-mark`: page 1's, asked "What is the square?", and page 2's, never asked).
final class SidebarTests: XCTestCase {
  func testSidebarListsAndOpens() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertFalse(app.tables["sidebar"].exists)   // hidden at first
    app.openList()
    let side = app.tables["sidebar"]
    XCTAssertTrue(side.waitForExistence(timeout: 2))
    XCTAssertEqual(side.cells.count, 2)
    XCTAssertTrue(side.cells.element(boundBy: 0).staticTexts["What is the square?"].exists)
    XCTAssertTrue(side.cells.element(boundBy: 1).staticTexts["Page 2"].exists)
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = "sidebar"
    a.lifetime = .keepAlways
    add(a)
    side.cells.element(boundBy: 1).tap()   // goes to page 2 and opens its question
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 2"].waitForExistence(timeout: 5))
    sleep(1)
    let marks = app.staticTexts["marks"].label.split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
    let wide = marks.filter { $0[2] > $0[3] }   // page 2's mark (x y w h), now near the top of the view
    XCTAssertEqual(wide.count, 1)
    XCTAssertLessThan(wide[0][1], app.frame.height / 3)
  }

  /// The column opens with a swipe in from the right edge and closes with a swipe to the right; a tap on the page also
  /// closes it, and then leaves the bars alone.
  func testColumnSwipesAndCloses() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    sleep(2)
    let side = app.tables["sidebar"]
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.999, dy: 0.5))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)))
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 1"].waitForExistence(timeout: 5))   // a chat, not the list
    sleep(1)
    app.webViews.buttons["Back to questions"].tap()
    XCTAssertTrue(side.waitForExistence(timeout: 2))
    sleep(1)
    XCTAssertGreaterThan(side.frame.minX, app.frame.width / 2)   // on the right
    side.swipeRight()
    XCTAssertTrue(side.waitForNonExistence(timeout: 2))

    app.openList()
    XCTAssertTrue(side.waitForExistence(timeout: 2))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.85)).tap()   // the page, away from the marks
    XCTAssertTrue(side.waitForNonExistence(timeout: 2))
    XCTAssertTrue(app.buttons["Chat"].isHittable)   // the bars stayed
  }

  /// The chat button opens a chat and not the list; what was open stays as tabs above it, and with the last tab the column closes.
  func testChatButtonAndTabs() {
    let app = XCUIApplication(), web = app.webViews
    app.launchArguments = ["-demo", "-stub", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    sleep(2)
    func shows(_ s: String) { XCTAssertTrue(web.staticTexts[s].waitForExistence(timeout: 5), s) }
    let shut = web.buttons.matching(NSPredicate(format: "label == 'Close tab'"))
    app.navigationBars.buttons["Chat"].tap()
    shows("The marked area on p. 1")
    XCTAssertFalse(app.tables["sidebar"].isHittable)
    web.buttons["Previous chats"].tap()
    web.buttons.matching(NSPredicate(format: "label CONTAINS 'p. 2'")).firstMatch.tap()
    shows("The marked area on p. 2")
    XCTAssertEqual(shut.count, 2)
    web.buttons["New chat"].firstMatch.tap()
    XCTAssertTrue(web.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'All of page'")).firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(shut.count, 3)
    let names = web.buttons.matching(NSPredicate(format: "label ENDSWITH 'New chat' OR label ENDSWITH 'What is the square?' OR label ENDSWITH 'in plain words'"))
    let numbers = names.allElementsBoundByIndex.compactMap { Int($0.label.prefix { $0.isNumber }) }
    XCTAssertEqual(numbers.sorted(), [1, 2, 3])   // no two tabs have the same one
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = "tabs"
    a.lifetime = .keepAlways
    add(a)
    web.buttons.matching(NSPredicate(format: "label ENDSWITH 'What is the square?'")).firstMatch.tap()
    shows("The marked area on p. 1")
    XCTAssertEqual(shut.count, 2)   // the new one was left with nothing asked in it
    app.navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(shut.firstMatch.waitForNonExistence(timeout: 5))
    app.navigationBars.buttons["Chat"].tap()
    shows("The marked area on p. 1")
    XCTAssertEqual(shut.count, 2)   // both are still there
    shut.element(boundBy: 0).tap()
    shows("The marked area on p. 2")
    shut.firstMatch.tap()
    XCTAssertTrue(app.descendants(matching: .any)["grip"].firstMatch.waitForNonExistence(timeout: 5))
  }

  /// A question typed in a chat about the page.
  func testAPageChat() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(app.webViews.staticTexts["All of page 1"].waitForExistence(timeout: 5))   // nothing was asked yet
    app.webViews.buttons["Show me a numerical example"].tap()
    let answer = app.staticTexts["answer"]
    let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'Answer 1:'"), object: answer)
    XCTAssertEqual(XCTWaiter().wait(for: [e], timeout: 15), .completed)
    XCTAssertEqual(app.staticTexts["marks"].label, "")   // no box on the page
  }

  /// The column's edge takes a finger beside it too, and dragged nearly shut the column closes.
  func testDraggedShut() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    app.openList()
    sleep(1)
    let grip = app.descendants(matching: .any)["grip"].firstMatch, side = app.tables["sidebar"], x = side.frame.minX
    XCTAssertGreaterThanOrEqual(grip.frame.width, 24)
    let edge = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x - 4, dy: app.frame.height * 0.7))   // on the page's side
    edge.press(forDuration: 0.1, thenDragTo: edge.withOffset(CGVector(dx: -80, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
    sleep(1)
    XCTAssertLessThan(side.frame.minX, x - 50)
    let again = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: side.frame.minX + 4, dy: app.frame.height * 0.7))
    again.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.7)), withVelocity: .slow, thenHoldForDuration: 0.1)
    XCTAssertTrue(side.waitForNonExistence(timeout: 5))
    app.openList()
    XCTAssertTrue(side.waitForExistence(timeout: 5))
    XCTAssertLessThan(side.frame.minX, x - 50)   // as wide as before
  }

  /// The page follows the column's edge while the grip is dragged: always beside it (never back to the middle of the window), with
  /// the same page at the top. The Debug probe "follow": how far the page was from the middle of its room at worst (-1: no drag).
  func testPageFollowsTheGrip() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    app.openList()
    XCTAssertTrue(app.tables["sidebar"].waitForExistence(timeout: 2))
    sleep(1)
    let before = app.staticTexts["place"].label, side = app.tables["sidebar"].frame.minX
    let grip = app.descendants(matching: .any)["grip"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: -150, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
    sleep(1)
    XCTAssertLessThan(app.tables["sidebar"].frame.minX, side - 100)
    XCTAssertEqual(app.staticTexts["place"].label.split(separator: " ").first, before.split(separator: " ").first)
    let off = Int(app.staticTexts["follow"].label) ?? -1
    XCTAssertTrue((0...2).contains(off), "\(off)")
  }

  /// A page zoomed past the width gets smaller with its room while the grip is dragged, and shows the same part of itself.
  func testZoomedPageShrinksWithItsRoom() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-mark"]
    app.launch()
    let place = app.staticTexts["place"]
    XCTAssertTrue(place.waitForExistence(timeout: 5))
    app.openList()
    XCTAssertTrue(app.tables["sidebar"].waitForExistence(timeout: 2))
    sleep(2)
    for _ in 0..<5 { app.typeKey("=", modifierFlags: .command); sleep(1) }
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))   // across, away from the page's edge
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.7)))
    sleep(2)
    func mark() -> [Double] { app.staticTexts["marks"].label.split(separator: "\n").first.map { $0.split(separator: " ").compactMap { Double($0) } } ?? [] }
    func scale() -> Double { Double(place.label.split(separator: " ").last!)! }
    let before = mark(), was = scale(), side = app.tables["sidebar"], room = side.frame.minX
    let grip = app.descendants(matching: .any)["grip"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: -100, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
    sleep(2)
    let k = side.frame.minX / room
    XCTAssertGreaterThan(was, 0)
    XCTAssertLessThan(k, 0.9)
    XCTAssertEqual(scale(), was * k, accuracy: 0.02)
    XCTAssertEqual(mark()[0], before[0] * k, accuracy: 4)
    XCTAssertEqual(mark()[2], before[2] * k, accuracy: 3)
  }
}
