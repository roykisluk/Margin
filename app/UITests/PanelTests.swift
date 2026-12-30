import XCTest

/// The chat panel, with answers from the app's stub (`-stub`: "Answer n: …" with an equation, in 4 seconds), not the
/// relay. The Debug probe "answer" reads "writing" while an answer comes, else the newest answer as saved.
final class PanelTests: XCTestCase {
  var app: XCUIApplication!

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String] = []) {
    app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub"] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    app.buttons["Box"].tap()   // a box around page 1's red square
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.36))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.475)))
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 1"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.webViews.buttons["Only Ask"].exists)   // a paper is not edited: a box only asks
    XCTAssertTrue(app.staticTexts["marks"].label.hasSuffix(" open"), "the box does not show before its question is asked")
  }

  var answer: String { app.staticTexts["answer"].label }

  func waitAnswer(_ test: @escaping (String) -> Bool, timeout: TimeInterval = 15) {
    let e = expectation(for: NSPredicate { _, _ in test(self.answer) }, evaluatedWith: nil)
    wait(for: [e], timeout: timeout)
  }

  /// The docked box takes a tap at its point: `box.tap()` brought up no keyboard there (twice in a row), while a tap
  /// at the same point does, as a real tap in the simulator does. The cursor is waited for, not the keyboard on the screen: a
  /// simulator that takes the Mac's keyboard for its own shows none.
  func type(_ box: XCUIElement, _ text: String) {
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText(text)
    sleep(1)   // the keyboard on the screen leaves and comes back (see `EditTests`)
  }

  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  /// A keyboard's letters all go into the ask box: none of them picks a tool while the chat has the keys.
  func testEveryLetterIsTyped() {
    launch()
    let box = app.webViews.textViews.firstMatch
    type(box, "")
    let tool = app.staticTexts["tool"].label, all = "abcdefghijklmnopqrstuvwxyz"
    for l in all { app.typeKey(String(l), modifierFlags: []) }
    sleep(1)
    XCTAssertEqual((box.value as? String)?.lowercased(), all)   // iPadOS may make the first one a capital
    XCTAssertEqual(app.staticTexts["tool"].label, tool)
  }

  /// The ask box has the cursor with no tap in it: for a new question, once the answer is there, and in a question opened again.
  func testChatIsReadyToType() {
    launch()
    let box = app.webViews.textViews.firstMatch
    func ready() { wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5) }
    ready()
    let ask = app.webViews.buttons["Ask"].firstMatch
    XCTAssertLessThanOrEqual(ask.frame.maxX, app.frame.maxX - 8, "the chat is shifted")
    app.typeText("What is beta?")
    XCTAssertEqual(box.value as? String, "What is beta?")
    app.typeKey("\n", modifierFlags: [])   // typed as text it would be a line break
    waitAnswer { $0.hasPrefix("Answer 1:") }
    ready()
    app.typeText("And rho?")
    XCTAssertEqual(box.value as? String, "And rho?")
    shot("ready")
    app.webViews.buttons["Back to questions"].tap()
    app.cells.firstMatch.tap()
    ready()
    app.typeText("Thanks")
    XCTAssertTrue((box.value as? String)?.hasSuffix("Thanks") == true, box.value as? String ?? "")
  }

  /// An empty question asks the default one; the answer's equation is drawn by MathJax (no "$" left as text); a
  /// follow-up continues from it, and a second question from the same answer makes two branches.
  func testAskFollowUpAndBranch() {
    launch()
    app.webViews.buttons["Ask"].firstMatch.tap()
    XCTAssertTrue(app.webViews.staticTexts["Explain this in plain words"].waitForExistence(timeout: 3))
    waitAnswer { $0.hasPrefix("Answer 1:") }
    sleep(2)
    shot("answer with math")
    XCTAssertEqual(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS '$'")).count, 0)

    let follow = app.webViews.textViews.firstMatch   // the one ask box, at the bottom: a follow-up to the newest answer
    type(follow, "Why?")
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0.hasPrefix("Answer 2:") }

    app.webViews.buttons["Branch here"].firstMatch.tap()   // under answer 1 (the newest, answer 2, has none)
    let box = app.webViews.textViews.firstMatch
    type(box, "And beta?")
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0.hasPrefix("Answer 3:") }
    sleep(1)
    shot("two branches")
    // Answer 1 now has two branches (rows "Why?" and "And beta?"): see the screenshot. Querying the web view once it
    // holds <details> rows hung XCTest here (iOS 27.2 simulator), so the saved turns are read instead.
    XCTAssertEqual(app.staticTexts["branches"].label, "2")
  }

  /// A repository picked in the library shows in the paper's row, goes with its questions, and None takes it away.
  func testRepository() {
    app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub", "-nodrag"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    func pick(_ name: String) {
      app.staticTexts["Demo"].press(forDuration: 1)
      app.buttons["Repository"].tap()
      XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5))
      if name != "None" { shot("repositories") }
      app.buttons[name].tap()
    }
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'reads Model code'")).firstMatch
    pick("Model code")
    XCTAssertTrue(row.waitForExistence(timeout: 3))
    shot("row")

    app.staticTexts["Demo"].tap()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    sleep(1)
    app.buttons["Box"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.36))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.475)))
    XCTAssertTrue(app.webViews.buttons["Ask"].firstMatch.waitForExistence(timeout: 5))
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0.hasSuffix("(Read Model code.)") }

    app.navigationBars.buttons["Library"].tap()
    pick("None")
    XCTAssertTrue(row.waitForNonExistence(timeout: 3))
  }

  /// Stop keeps the partial answer, marked incomplete, with Retry; Retry writes it again in full.
  func testStopThenRetry() {
    launch()
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0 == "writing" }
    sleep(1)
    app.webViews.buttons["Stop"].tap()
    waitAnswer { $0.hasSuffix("[incomplete]") }
    XCTAssertTrue(app.webViews.staticTexts["The answer stopped before the end."].exists)
    shot("stopped")
    app.webViews.buttons["Retry"].tap()
    waitAnswer { $0.hasPrefix("Answer 2:") && !$0.hasSuffix("[incomplete]") }
    XCTAssertFalse(app.webViews.staticTexts["The answer stopped before the end."].exists)
  }

  /// A Retry that fails keeps the partial answer it was to replace.
  func testFailedRetryKeepsPartial() {
    launch(["-offline2"])
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0 == "writing" }
    sleep(1)
    app.webViews.buttons["Stop"].tap()
    waitAnswer { $0.hasSuffix("[incomplete]") }
    let partial = answer
    app.webViews.buttons["Retry"].tap()
    let err = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'No connection'")).firstMatch
    XCTAssertTrue(err.waitForExistence(timeout: 10))
    XCTAssertEqual(answer, partial)
    XCTAssertTrue(answer.hasPrefix("Answer 1:"), answer)
  }

  /// No connection: the question stays, the panel says why, and Retry asks again.
  func testOfflineThenRetry() {
    launch(["-offline"])
    app.webViews.buttons["Ask"].firstMatch.tap()
    let err = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'No connection'")).firstMatch
    XCTAssertTrue(err.waitForExistence(timeout: 10))
    shot("offline")
    app.webViews.buttons["Retry"].tap()
    waitAnswer { $0.hasPrefix("Answer 2:") }
  }

  /// A box drawn and left without a question leaves nothing on the page.
  func testUnaskedBoxGoes() {
    launch()
    shot("new question")
    app.webViews.buttons["Back to questions"].tap()
    sleep(1)
    XCTAssertEqual(app.staticTexts["marks"].label, "")
  }

  /// One tap on a question offered in a new chat asks it.
  func testOfferedQuestion() {
    launch()
    app.webViews.buttons["Show me a numerical example"].tap()
    waitAnswer { $0.hasPrefix("Answer 1:") }
    XCTAssertFalse(app.webViews.buttons["Show me a numerical example"].exists)
  }

  /// The clock lists this document's chats (`-mark`: one on page 1, one on page 2); the search narrows them, and a tap opens one.
  func testPreviousChats() {
    app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub", "-mark"]
    app.launch()
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))
    sleep(2)
    app.navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 1"].waitForExistence(timeout: 5))
    sleep(1)
    let place = app.staticTexts["place"].label
    app.webViews.buttons["Previous chats"].tap()
    let rows = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'p. 1' OR label CONTAINS 'p. 2'"))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(rows.count, 2)
    shot("previous chats")
    let find = app.webViews.textFields["Search chats"]
    find.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: find)], timeout: 5)
    find.typeText("page 2")
    wait(for: [expectation(for: NSPredicate { _, _ in rows.count == 1 }, evaluatedWith: nil)], timeout: 5)
    rows.firstMatch.tap()
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 2"].waitForExistence(timeout: 5))
    XCTAssertNotEqual(app.staticTexts["place"].label, place)   // the page went along
  }

  /// Delete asks twice, then the question and its mark are gone.
  func testDelete() {
    launch()
    app.webViews.buttons["Ask"].firstMatch.tap()
    waitAnswer { $0.hasPrefix("Answer 1:") }
    XCTAssertEqual(app.staticTexts["marks"].label.split(separator: "\n").count, 1)
    app.webViews.buttons["Delete"].tap()
    app.webViews.buttons["Delete?"].tap()
    sleep(1)
    XCTAssertEqual(app.staticTexts["marks"].label, "")
  }

  /// A diagram and a plot are drawn in the answer, and neither shows its source.
  func testDrawings() {
    launch(["-draws"])
    app.webViews.buttons["Show me a numerical example"].tap()
    XCTAssertTrue(app.webViews.images["Diagram"].waitForExistence(timeout: 20))
    XCTAssertTrue(app.webViews.images["Plot"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.webViews.staticTexts["This could not be drawn."].exists)
    app.webViews.firstMatch.swipeUp()
    sleep(1)
    shot("drawings")
  }

  /// In a document that Claude edits a new chat offers its questions too, and they only ask.
  func testOfferedInADocument() {
    app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub", "-document"]
    app.launch()
    XCTAssertTrue(app.navigationBars.buttons["Chat"].waitForExistence(timeout: 10))
    sleep(1)
    app.navigationBars.buttons["Chat"].tap()
    let b = app.webViews.buttons["Show me a numerical example"]
    XCTAssertTrue(b.waitForExistence(timeout: 5))
    shot("offered")
    b.tap()
    waitAnswer { $0.hasPrefix("Answer 1:") }
    XCTAssertEqual(app.staticTexts["editSent"].label, "")
  }
}
