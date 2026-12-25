import XCTest

/// Edit mode with the stub relay: a finger stands in for the Pencil (`-fingerPencil`).
final class EditTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String]) {
    app.launchArguments = ["-demo", "-stub", "-fingerPencil"] + args
    app.launch()
  }

  func write() {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.52)))
  }

  func wait(_ id: String, _ text: String, _ seconds: TimeInterval = 15) {
    let e = expectation(for: NSPredicate(format: "label == %@", text), evaluatedWith: app.staticTexts[id])
    wait(for: [e], timeout: seconds)
  }

  /// A document opens with the pen in hand; Send takes the marks, the new build comes in without them, Undo takes it back.
  func testSendAndUndo() {
    launch(["-document"])
    let send = app.navigationBars.buttons["Send Marks"]
    XCTAssertTrue(send.waitForExistence(timeout: 10))
    wait("tool", "pen yellow")
    XCTAssertFalse(send.isEnabled)
    write()
    wait("ink", "0 1")
    XCTAssertTrue(send.isEnabled)
    send.tap()
    wait("edit", "Editing page 1…")
    wait("edit", "Edited the page.")
    XCTAssertEqual(app.staticTexts["ink"].label, "")
    XCTAssertFalse(send.isEnabled)
    app.buttons.matching(NSPredicate(format: "label == 'Undo'")).allElementsBoundByIndex.last!.tap()   // the first is the bar's
    wait("edit", "Undone.")
  }

  /// Types a text (T) where nothing is, with Esc at the end; the pen is in hand again.
  func type(_ text: String, _ x: Double, _ y: Double) {
    app.typeKey("t", modifierFlags: [])
    wait("tool", "text yellow")
    app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    XCTAssertTrue(app.textViews["textBox"].waitForExistence(timeout: 5))
    app.textViews["textBox"].typeText(text)
    app.buttons["esc"].tap()
    XCTAssertTrue(app.textViews["textBox"].waitForNonExistence(timeout: 5))
    app.typeKey("d", modifierFlags: [])
    wait("tool", "pen yellow")
  }

  func texts() -> [String] {
    app.staticTexts["texts"].label.split(separator: "\n").map { String($0.split(separator: " ", maxSplits: 5)[5]) }
  }

  /// A page with only a typed text is a marked one: Claude gets the words, and they go once acted on.
  func testTypedTextIsSent() {
    launch(["-document"])
    wait("tool", "pen yellow")
    let send = app.navigationBars.buttons["Send Marks"]
    XCTAssertFalse(send.isEnabled)
    type("say it in words", 0.3, 0.6)
    XCTAssertTrue(send.isEnabled)
    send.tap()
    wait("editSent", "page 1: 0 strokes, texts: say it in words")
    wait("edit", "Edited the page.")
    XCTAssertEqual(texts(), [])
    XCTAssertFalse(send.isEnabled)
  }

  /// Pen and text go together; what was typed after Send stays for the next time.
  func testTextTypedMeanwhileStays() {
    launch(["-document"])
    wait("tool", "pen yellow")
    write()
    wait("ink", "0 1")
    type("first", 0.3, 0.6)
    let send = app.navigationBars.buttons["Send Marks"]
    send.tap()
    type("second", 0.3, 0.4)
    wait("edit", "Edited the page.")
    XCTAssertEqual(app.staticTexts["editSent"].label, "page 1: 1 strokes, texts: first")
    XCTAssertEqual(texts(), ["second"])
    XCTAssertEqual(app.staticTexts["ink"].label, "")
    XCTAssertTrue(send.isEnabled)
  }

  /// Claude changed nothing: everything stays on the page.
  func testMarksStayWhenNothingChanged() {
    launch(["-document", "-unsure"])
    wait("tool", "pen yellow")
    write()
    wait("ink", "0 1")
    type("this one", 0.3, 0.6)
    app.navigationBars.buttons["Send Marks"].tap()
    wait("edit", "I changed nothing: which of the two do you mean?")
    XCTAssertEqual(texts(), ["this one"])
    XCTAssertEqual(app.staticTexts["ink"].label, "0 1")
  }

  /// No Send needed: turning the page sends the marks of the page left.
  func testTurningThePageSends() {
    launch(["-document"])
    wait("tool", "pen yellow")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Pages"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 60, dy: -58)).tap()   // the last of the three
    wait("edit", "Edited the page.")
    XCTAssertEqual(app.staticTexts["ink"].label, "")
  }

  /// Back to the library sends too, and the edit is finished there: opened again, the page is without its marks.
  func testLeavingSends() {
    launch(["-document"])
    wait("tool", "pen yellow")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Library"].tap()
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'edits Talks/labor/main.typ'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    sleep(5)   // the stub's edit takes about 2 s; nothing in the library shows it
    row.tap()
    wait("tool", "pen yellow")
    wait("ink", "")
    XCTAssertFalse(app.navigationBars.buttons["Send Marks"].isEnabled)
  }

  /// The library lists the relay's documents, and keeps one that was opened.
  func testLibrary() {
    launch([])
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.navigationBars.buttons["Send Marks"].exists)   // a paper is not edited
    app.navigationBars.buttons["Library"].tap()
    app.navigationBars.buttons["Edit a Document"].tap()
    let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'labor'")).firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 5))
    item.tap()
    XCTAssertTrue(app.navigationBars.buttons["Send Marks"].waitForExistence(timeout: 10))
    app.navigationBars.buttons["Library"].tap()
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'edits Talks/labor/main.typ'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
  }
}
