import XCTest

/// A call with the stub relay. `-ear` stands in for the microphone: a word every tenth of a second from the start of the call, and as long
/// a silence for every empty phrase. The stub's answer takes 4 seconds.
final class CallTests: XCTestCase {
  let app = XCUIApplication()
  let call = XCUIApplication().navigationBars.buttons["Call Claude"], end = XCUIApplication().navigationBars.buttons["End Call"]

  override func setUp() { continueAfterFailure = false }

  /// Opens the demo PDF with the pen in hand.
  func launch(_ said: String, _ args: [String] = []) {
    app.launchArguments = ["-demo", "-stub", "-fingerPencil", "-ear", said] + args
    app.launch()
    XCTAssertTrue(call.waitForExistence(timeout: 10))
    app.typeKey("d", modifierFlags: [])
    wait("tool", "label == 'pen blue'")
  }

  func silence(_ seconds: Double) -> String { String(repeating: "|", count: Int(seconds * 10)) }

  func write(_ y: Double = 0.5) {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.02)))
  }

  /// Goes to the page in the middle of the Pages strip (here a finger draws and does not scroll).
  func turn() {
    let p = app.staticTexts["place"], before = p.label
    app.navigationBars.buttons["Pages"].tap()
    sleep(1)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: -58)).tap()
    sleep(1)
    app.navigationBars.buttons["Pages"].tap()
    XCTAssertNotEqual(p.label.prefix(2), before.prefix(2))
  }

  func wait(_ id: String, _ format: String, _ seconds: TimeInterval = 20) {
    wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: app.staticTexts[id])], timeout: seconds)
  }

  /// The turns asked, as "page 1, 1 strokes, turn 1", with the id of their conversation.
  func sent() -> [(what: String, id: String, words: String)] {
    app.staticTexts["callSent"].label.split(separator: "\n").map {
      let a = $0.components(separatedBy: " of "), b = a[1].components(separatedBy: ": ")
      return (a[0], b[0], b[1])
    }
  }

  func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

  /// An answer of four sentences is said in one voice, though the relay takes longer for them than one request waits.
  func testOneVoiceForAWholeAnswer() {
    launch("What does this say?", ["-busyvoice"])
    call.tap()
    wait("callVoices", "label == 'relay relay relay relay'", 50)
    end.tap()
  }

  /// Outside edit mode what is said is a question about the page with its marks; it is in the list and can be gone on with there.
  func testQuestionWithAMark() {
    launch("What does this say?")
    write()
    wait("ink", "label == '0 1'")
    call.tap()
    wait("callSent", "label CONTAINS 'What does this say?'")
    XCTAssertEqual(sent().map(\.what), ["page 1, 1 strokes, turn 1"])
    wait("call", "label CONTAINS 'Answering'")
    shot("speaking")
    let delay = XCTAttachment(string: app.staticTexts["callDelay"].label)
    delay.name = "seconds from the last word to the request"
    delay.lifetime = .keepAlways
    add(delay)
    wait("call", "label BEGINSWITH 'Listening'", 60)
    end.tap()
    XCTAssertTrue(app.staticTexts["call"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(call.exists)
    app.openList()
    app.cells.containing(NSPredicate(format: "label CONTAINS 'What does this say?'")).firstMatch.tap()
    XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'so a patient household'")).firstMatch.waitForExistence(timeout: 10))
    shot("in the list")
  }

  /// Two turns are one conversation. The second is said into the answer to the first, which goes on to its end; then it is asked.
  func testTwoTurnsAreOneConversation() {
    launch("What is rho?" + silence(7) + "And what is beta?", ["-busyvoice"])
    call.tap()
    wait("call", "label BEGINSWITH 'Answering, yours is next' AND label CONTAINS 'And what is beta?'", 30)
    XCTAssertEqual(sent().count, 1)
    wait("callSent", "label CONTAINS 'And what is beta?'", 60)
    XCTAssertTrue(app.staticTexts["callVoices"].label.hasPrefix("relay relay relay relay"), app.staticTexts["callVoices"].label)
    XCTAssertEqual(sent().map(\.what), ["page 1, 0 strokes, turn 1", "page 1, 0 strokes, turn 3"])
    XCTAssertEqual(Set(sent().map(\.id)).count, 1)
  }

  /// Skip ends the answer being said, and what was said into it is asked at once.
  func testSkip() {
    launch("What is rho?" + silence(7) + "And what is beta?", ["-busyvoice"])
    call.tap()
    wait("call", "label BEGINSWITH 'Answering, yours is next'", 30)
    app.buttons["Skip"].tap()
    wait("callSent", "label CONTAINS 'And what is beta?'", 5)
    XCTAssertEqual(sent().map(\.what), ["page 1, 0 strokes, turn 1", "page 1, 0 strokes, turn 3"])
    XCTAssertFalse(app.staticTexts["callVoices"].label.hasPrefix("relay relay relay relay"))
  }

  /// The pen draws during a call; a mark made before the answer is heard goes with the question it belongs to.
  func testPenTakesTheQuestionBack() {
    launch("What about this one?")
    call.tap()
    wait("callSent", "label CONTAINS 'turn 1'")
    write()
    wait("ink", "label == '0 1'")
    wait("callSent", "label CONTAINS '1 strokes'")
    XCTAssertEqual(sent().map(\.what), ["page 1, 0 strokes, turn 1", "page 1, 1 strokes, turn 1"])
    XCTAssertEqual(sent().map(\.words), ["What about this one?", "What about this one?"])
  }

  /// The call ends in the middle of an answer: that one is written to its end all the same.
  func testEndDuringAnAnswer() {
    launch("What is rho?")
    call.tap()
    wait("callSent", "label CONTAINS 'What is rho?'")
    app.buttons["End"].tap()
    XCTAssertTrue(app.staticTexts["call"].waitForNonExistence(timeout: 5))
    app.openList()
    app.cells.containing(NSPredicate(format: "label CONTAINS 'What is rho?'")).firstMatch.tap()
    XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'has a low'")).firstMatch.waitForExistence(timeout: 15))
    XCTAssertFalse(app.webViews.buttons["Retry"].exists)
  }

  /// In edit mode the same words are an edit of the page with its marks, once: the page's own timer keeps out of it.
  func testEditMode() {
    launch(silence(3) + "Make this bigger.", ["-document"])
    call.tap()
    write()
    wait("ink", "label == '0 1'")
    wait("edit", "label == 'Editing page 1…'")
    let asked = app.staticTexts["editSent"].label
    XCTAssertTrue(asked.hasPrefix("page 1: 1 strokes") && asked.contains("on a call") && asked.contains("The author writes: Make this bigger."), asked)
    shot("editing")
    wait("edit", "label == 'Edited the page.'")
    wait("ink", "label == ''")
    XCTAssertEqual(app.staticTexts["callSent"].label, "")   // it was no question
    turn()   // and the call ends: nothing more goes
    end.tap()
    sleep(3)
    XCTAssertEqual(app.staticTexts["editSent"].label, asked)
  }

  /// Marked without a word, then scrolled on: what is said there is about the page in view, not the marked one.
  func testAMarkOutOfSightIsLeft() {
    launch(silence(15) + "Make this shorter.", ["-document", "-long"])
    call.tap()
    write(0.25)
    wait("ink", "label == '0 1'")
    turn()
    XCTAssertEqual(app.staticTexts["call"].label, "Listening")   // nothing was said yet
    wait("editSent", "label CONTAINS 'The author writes: Make this shorter.'", 30)
    let asked = app.staticTexts["editSent"].label
    XCTAssertGreaterThan(Int(asked.dropFirst(5).prefix { $0.isNumber })!, 2, asked)
    XCTAssertTrue(asked.contains(": 0 strokes"), asked)
  }

  /// Two pages in view: a typed note says which one is meant, as a stroke does, also while it is still being typed.
  func note(_ finish: () -> Void) {
    launch("What is this?" + silence(18) + "And this note?", ["-long"])
    call.tap()
    wait("callSent", "label CONTAINS 'What is this?'")
    app.typeKey("t", modifierFlags: [])
    wait("tool", "label BEGINSWITH 'text'")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)).tap()
    XCTAssertTrue(app.textViews["textBox"].waitForExistence(timeout: 5))
    app.textViews["textBox"].typeText("why")
    finish()
    wait("callSent", "label CONTAINS 'And this note?'", 40)
    XCTAssertEqual(sent().map { $0.what.prefix(6) }, ["page 2", "page 1"])
    XCTAssertTrue(app.textViews["textBox"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["texts"].label.hasSuffix("why"))
  }
  func testATypedNoteIsAMark() {
    note {
      app.buttons["esc"].tap()
      XCTAssertTrue(app.textViews["textBox"].waitForNonExistence(timeout: 5))
    }
  }
  func testANoteBeingTypedIsAMark() { note {} }

  /// What is said about a page that is being edited waits, for all to see.
  func testBusyPageWaits() {
    launch("Make this bigger." + silence(4) + "And this one red.", ["-document", "-later"])
    call.tap()
    wait("call", "label CONTAINS 'Waiting: page 1 is being edited' AND label CONTAINS 'And this one red.'")
    shot("waiting")
    wait("editSent", "label CONTAINS 'The author replies now: And this one red.'", 60)
  }

  func testMute() {
    launch(silence(3) + "Not for Claude.")
    call.tap()
    app.buttons["Mute"].tap()
    wait("call", "label BEGINSWITH 'Muted'")
    sleep(6)
    XCTAssertEqual(app.staticTexts["callSent"].label, "")
  }

  /// A call from the chat stays in it: its state and time over the ask box, the words as turns, and what is typed is answered aloud too.
  func testCallInTheChat() {
    launch(silence(4) + "What is rho?")
    app.navigationBars.buttons["Chat"].tap()
    let web = app.webViews, bar = app.staticTexts["call"]
    func says(_ s: String, _ seconds: TimeInterval = 20) { XCTAssertTrue(web.staticTexts[s].waitForExistence(timeout: seconds), s) }
    XCTAssertTrue(web.buttons["Start voice call"].waitForExistence(timeout: 5))
    web.buttons["Start voice call"].tap()
    XCTAssertTrue(web.buttons["End call"].waitForExistence(timeout: 5))
    says("Listening")
    XCTAssertFalse(web.buttons["Start voice call"].exists)
    XCTAssertFalse(bar.exists)
    shot("listening")
    wait("callSent", "label CONTAINS 'What is rho?'")
    says("What is rho?")
    says("Answering")
    shot("answering")
    says("Listening", 60)
    let box = web.textViews.firstMatch
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText("And beta?")
    sleep(1)
    web.buttons["Ask"].firstMatch.tap()
    says("Answering")
    app.navigationBars.buttons["Chat"].tap()   // the chat out of sight: the bar over the page
    XCTAssertTrue(bar.waitForExistence(timeout: 5))
    app.navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(web.buttons["End call"].waitForExistence(timeout: 5))
    XCTAssertFalse(bar.exists)
    sleep(1)
    web.buttons["Mute"].tap()
    XCTAssertTrue(web.buttons["Unmute"].waitForExistence(timeout: 5))
    web.buttons["End call"].tap()
    XCTAssertTrue(web.buttons["Start voice call"].waitForExistence(timeout: 5))
    XCTAssertTrue(call.exists)
    XCTAssertFalse(bar.exists)
  }

  /// In edit mode the words of a call from the chat become an edit, and the chat goes over to it.
  func testEditCallInTheChat() {
    launch(silence(4) + "Make this bigger.", ["-document"])
    app.navigationBars.buttons["Chat"].tap()
    XCTAssertTrue(app.webViews.buttons["Start voice call"].waitForExistence(timeout: 5))
    app.webViews.buttons["Start voice call"].tap()
    wait("editSent", "label CONTAINS 'Make this bigger.'")
    XCTAssertTrue(app.staticTexts["editSent"].label.hasPrefix("page 1: 0 strokes"), app.staticTexts["editSent"].label)
    XCTAssertTrue(app.webViews.staticTexts["Edited the page."].waitForExistence(timeout: 20))
    XCTAssertTrue(app.webViews.buttons["End call"].exists)
    XCTAssertFalse(app.staticTexts["call"].exists)
  }

  /// The connection is lost for a moment: the question is asked again, and the call goes on.
  func testALostConnectionComesBack() {
    launch("What is rho?", ["-offline"])
    call.tap()
    wait("call", "label BEGINSWITH 'Reconnecting'")
    wait("call", "label BEGINSWITH 'Answering'")
    wait("call", "label BEGINSWITH 'Listening'", 60)
    XCTAssertEqual(sent().count, 1)
  }

  func testNoConnectionEndsTheCall() {
    launch("What is rho?", ["-gone"])
    call.tap()
    wait("call", "label == 'The connection is gone, so the call has ended.'", 40)
    XCTAssertTrue(call.exists)
    swipeUp(app.staticTexts["call"])   // this one may be swiped away
    XCTAssertTrue(app.staticTexts["call"].waitForNonExistence(timeout: 5))
  }

  func swipeUp(_ e: XCUIElement) {
    let c = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -60)))
  }

  /// The call's bar is at the page's right side, all of it to be read, with the card of Claude's reply under it. A swipe does not
  /// put it away, as it does the card. `whole`: the column covers the page when it is open.
  func bars(_ name: String, _ way: UIDeviceOrientation = .portrait, _ args: [String] = [], whole: Bool = false) {
    XCUIDevice.shared.orientation = way
    addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
    launch("Make the red square in the middle a little bigger, and move the sentence under it up.", ["-document", "-wordy"] + args)
    call.tap()
    wait("edit", "label BEGINSWITH 'I moved the red square'", 40)
    wait("call", "label BEGINSWITH 'Listening'", 40)
    let bar = app.staticTexts["call"], card = app.staticTexts["edit"], hangUp = app.buttons["End"], window = app.windows.firstMatch.frame
    func check(_ part: String) {
      shot("\(name), \(part)")
      XCTAssertTrue(bar.isHittable && hangUp.isHittable && app.buttons["Mute"].isHittable, part)
      XCTAssertGreaterThan(bar.frame.height, 40, part)   // the state and two lines of words
    }
    check("page")
    XCTAssertGreaterThan(card.frame.minY, hangUp.frame.maxY)
    XCTAssertGreaterThan(bar.frame.maxX, window.maxX - 60)
    swipeUp(bar)
    sleep(1)
    XCTAssertTrue(bar.exists && call.exists == false)
    app.openList()
    sleep(2)
    check("column")
    if !whole { XCTAssertGreaterThan(card.frame.minY, hangUp.frame.maxY) }
    hangUp.tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertTrue(call.exists)
  }
  func testBarsUpright() { bars("upright") }
  func testBarsLandscape() { bars("landscape", .landscapeLeft) }
  func testBarsNarrow() { bars("narrow", .portrait, ["-compact"], whole: true) }

  /// One microphone: dictation ends the call, and the call ends dictation.
  func testDictationAndTheCall() {
    launch(silence(30))
    call.tap()
    wait("call", "label == 'Listening'")
    box()
    app.webViews.buttons["Dictate"].tap()
    wait("dictation", "label == 'Listening…'")
    XCTAssertFalse(app.staticTexts["call"].exists)
    call.tap()   // with a chat open: the call goes on in it
    XCTAssertTrue(app.webViews.buttons["End call"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["call"].exists)
    XCTAssertFalse(app.staticTexts["dictation"].exists)
  }

  /// Draws an Ask box, which opens the chat.
  func box() {
    app.typeKey("b", modifierFlags: [])
    write(0.4)
    XCTAssertTrue(app.webViews.buttons["Dictate"].waitForExistence(timeout: 5))
  }

  func testLeavingEndsTheCall() {
    launch(silence(20))
    call.tap()
    wait("call", "label == 'Listening'")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.cells.staticTexts["Demo"].firstMatch.tap()   // the first row is the reading lists'
    XCTAssertTrue(call.waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["call"].exists)
  }
}
