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
    let answer = app.textViews["answer"]
    XCTAssertTrue(answer.waitForExistence(timeout: 3))
    XCTAssertEqual(answer.value as? String, "A red square.")
    XCTAssertTrue(marks().contains { $0.open })
    shot("reopened")
    app.swipeDown(velocity: .fast)   // the sheet goes; the mark is no longer open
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
