import XCTest

/// Reading lists: from a paper's menu with pages and a note, a title without a PDF, the order, the tick, and opening at the page.
final class ReadingListTests: XCTestCase {
  func library(_ more: [String] = []) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-nodrag"] + more
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    return app
  }

  func shot(_ app: XCUIApplication, _ name: String) {
    let s = XCTAttachment(screenshot: app.screenshot()); s.name = name; s.lifetime = .keepAlways; add(s)
  }

  /// The field, a text field or, where it grows, a text view.
  func type(_ app: XCUIApplication, _ field: String, _ text: String) {
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", field)).firstMatch
    XCTAssertTrue(f.waitForExistence(timeout: 3), field)
    f.tap()
    f.typeText(text)
  }

  func item(_ app: XCUIApplication, _ start: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
  }

  /// Demo in a new list "Networks", with these pages.
  func addDemo(_ app: XCUIApplication, pages: String) {
    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Add to Reading List"].tap()
    app.buttons["New List…"].tap()
    app.alerts.textFields.firstMatch.typeText("Networks")
    sleep(1)
    app.alerts.buttons["Save"].tap()
    type(app, "14-22", pages)
    type(app, "Why, and what to look for", "skip the proofs")
    shot(app, "form")
    app.navigationBars["To Read"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["To Read"].waitForNonExistence(timeout: 3))
    app.staticTexts["Reading Lists"].tap()
    XCTAssertTrue(app.staticTexts["0 of 1 read"].waitForExistence(timeout: 3))
    app.staticTexts["Networks"].tap()
    XCTAssertTrue(item(app, "1. Demo").waitForExistence(timeout: 3))
  }

  func testListOrderTickAndRelaunch() {
    let app = library()
    addDemo(app, pages: "2")
    XCTAssertTrue(item(app, "1. Demo").label.contains("skip the proofs"))

    app.navigationBars.buttons["Add Item"].tap()
    XCTAssertFalse(app.navigationBars["To Read"].buttons["Save"].isEnabled)   // nothing to read yet
    type(app, "Title", "Book, ch. 4")
    app.navigationBars["To Read"].buttons["Save"].tap()
    XCTAssertTrue(item(app, "2. Book, ch. 4").waitForExistence(timeout: 3))
    XCTAssertTrue(item(app, "2. Book, ch. 4").label.contains("No PDF in the library"))

    item(app, "2. Book").press(forDuration: 1, thenDragTo: item(app, "1. Demo"), withVelocity: .slow, thenHoldForDuration: 1)
    XCTAssertTrue(item(app, "1. Book, ch. 4").waitForExistence(timeout: 5))
    XCTAssertTrue(item(app, "2. Demo").exists)

    app.buttons["Not read: Demo"].tap()
    XCTAssertTrue(app.buttons["Read: Demo"].waitForExistence(timeout: 3))

    app.navigationBars.buttons["Edit List"].tap()
    type(app, "Rewriting section 3", "the theory section")
    app.navigationBars["Edit List"].buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["the theory section"].waitForExistence(timeout: 3))
    shot(app, "list")

    app.terminate()
    app.launchArguments = ["-library"]
    app.launch()
    app.staticTexts["Reading Lists"].tap()
    XCTAssertTrue(app.staticTexts["1 of 2 read · the theory section"].waitForExistence(timeout: 3))
    shot(app, "lists")
    app.staticTexts["Networks"].tap()
    XCTAssertTrue(item(app, "1. Book, ch. 4").waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["Read: Demo"].exists)
  }

  /// `place` starts with the page, from 0.
  func testOpensAtThePage() {
    let app = library()
    addDemo(app, pages: "2")
    item(app, "1. Demo").tap()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    let there = NSPredicate(format: "label BEGINSWITH '1 '")
    XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: there, evaluatedWith: app.staticTexts["place"])], timeout: 5), .completed,
                   app.staticTexts["place"].label)
    app.navigationBars.buttons["Networks"].tap()   // back to the list, not to the library
    XCTAssertTrue(item(app, "1. Demo").waitForExistence(timeout: 3))
  }

  func testPagePastTheEndOpensTheLastOne() {
    let app = library()
    addDemo(app, pages: "825-848")
    item(app, "1. Demo").tap()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertFalse(app.staticTexts["place"].label.hasPrefix("0 "), app.staticTexts["place"].label)
  }

  /// A paper gone from the library keeps its row; the lists stay in reach when the library is empty; a list is deleted after asking.
  func testPaperRemovedThenListDeleted() {
    let app = library()
    addDemo(app, pages: "2")
    app.navigationBars.buttons["Reading Lists"].tap()
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Remove from Library"].tap()
    app.alerts.buttons["Remove"].tap()
    XCTAssertTrue(app.staticTexts["No PDFs yet"].waitForExistence(timeout: 3))
    app.buttons["Reading Lists"].tap()
    app.staticTexts["Networks"].tap()
    XCTAssertTrue(item(app, "1. Demo").waitForExistence(timeout: 3))
    XCTAssertTrue(item(app, "1. Demo").label.contains("No PDF in the library"))
    app.navigationBars.buttons["Reading Lists"].tap()
    let row = app.cells.containing(.staticText, identifier: "Networks").firstMatch
    row.swipeLeft()
    app.buttons["Delete"].firstMatch.tap()
    XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 3))
    app.alerts.buttons["Delete"].tap()
    XCTAssertTrue(app.staticTexts["No Reading Lists"].waitForExistence(timeout: 3))
  }
}
