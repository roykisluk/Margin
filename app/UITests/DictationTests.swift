import XCTest

/// Dictation and what a finger's tap does, with words from the app's stand-in for the microphone (`-ear "phrase|phrase"`, a word
/// each 0.1 s). `-tap dictate`: the choice in Tools > Finger Tap. The bar that says it listens is `dictation`. ⌘ D speaks at once, V picks the
/// Dictate tool, and the chat has a microphone.
final class DictationTests: XCTestCase {
  let app = XCUIApplication()
  let words = "Why is this|. And how"

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String] = [], ear: String? = nil) {
    app.launchArguments = ["-demo", "-stub", "-ear", ear ?? words] + args
    app.launch()
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 10))
    sleep(2)
  }

  var box: XCUIElement { app.webViews.textViews.firstMatch }
  var field: XCUIElement { app.textViews["textBox"] }
  var note: XCUIElement { app.textViews["liveNote"] }
  var bar: XCUIElement { app.staticTexts["dictation"] }
  var mic: XCUIElement { app.webViews.buttons["Dictate"] }
  var micOn: XCUIElement { app.webViews.buttons["Stop Dictating"] }
  var asked: XCUIElement { app.webViews.staticTexts["The marked area on p. 1"] }
  func key(_ k: String) { app.typeKey(k, modifierFlags: []) }
  /// ⌘ D. XCUITest's first ⌘ keys to an app it launched again never arrive, so it is pressed until it has worked.
  func commandD(until done: () -> Bool) {
    for _ in 0..<4 {
      app.typeKey("d", modifierFlags: .command)
      for _ in 0..<8 { if done() { return }; usleep(250_000) }
    }
    XCTFail("⌘ D did nothing")
  }
  func speak() { commandD { bar.exists } }
  func quiet() { commandD { !bar.exists } }
  func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

  func waitFor(_ e: XCUIElement, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
    for _ in 0..<40 where e.value as? String != value { usleep(250_000) }
    XCTAssertEqual(e.value as? String, value, file: file, line: line)
  }
  func tool(_ letter: String, _ name: String) {
    key(letter)
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH %@", name), evaluatedWith: app.staticTexts["tool"])], timeout: 5)
  }
  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  /// ⌘ D opens an Ask box, the words land in it, and stay after the second ⌘ D; nothing is sent. Then the box has the keys: a "v" is
  /// a letter, and what is typed goes on where the words end.
  func testKeyOpensTheAskBox() {
    launch()
    speak()
    XCTAssertTrue(asked.waitForExistence(timeout: 5))
    waitFor(box, "Why is this. And how")
    XCTAssertEqual(bar.label, "Listening…")
    shot("listening")
    quiet()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText(" v")
    waitFor(box, "Why is this. And how v")
    XCTAssertEqual(app.staticTexts["answer"].label, "")
    XCTAssertFalse(bar.exists)
  }

  /// Claude's reply on a document is a card at the page's top right. Dictation opens the column, which makes the page narrower: the
  /// card is beside dictation's bar where both fit (`beside`), else below it, and goes back up after. A swipe up stops, as Stop does.
  func besideTheReply(_ orientation: UIDeviceOrientation, column share: Double = 0.38, beside: Bool = false) {
    XCUIDevice.shared.orientation = orientation
    addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
    launch(["-document", "-wordy", "-fingerPencil", "-columnShare", "<real>\(share)</real>"])
    let card = app.staticTexts["edit"], stop = app.buttons["Stop"]
    at(0.3, 0.5).press(forDuration: 0.05, thenDragTo: at(0.6, 0.52))
    app.navigationBars.buttons["Send Marks"].tap()
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH 'I moved the red square'"), evaluatedWith: card)], timeout: 20)
    let top = card.frame.minY
    speak()
    waitFor(box, "Why is this. And how")
    XCTAssertEqual(bar.label, "Listening…")
    shot(beside ? "beside the reply" : "above the reply")
    if beside {
      XCTAssertGreaterThan(card.frame.minX, max(bar.frame.maxX, stop.frame.maxX))
      XCTAssertEqual(card.frame.minY, top, accuracy: 1)
    } else {
      XCTAssertGreaterThan(card.frame.minY, max(bar.frame.maxY, stop.frame.maxY))
    }
    XCTAssertTrue(stop.isHittable)
    XCTAssertTrue(card.isHittable)
    let middle = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -60)))
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertTrue(mic.exists)
    XCTAssertEqual(card.frame.minY, top, accuracy: 1)
  }
  func testReplyBesideTheBar() { besideTheReply(.landscapeLeft, column: 0.25, beside: true) }
  func testReplyBelowTheBarInLandscape() { besideTheReply(.landscapeLeft) }
  func testReplyBelowTheBar() { besideTheReply(.portrait) }

  func testEscStops() {
    launch()
    speak()
    waitFor(box, "Why is this. And how")
    app.buttons["esc"].tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertEqual(box.value as? String, "Why is this. And how")
  }

  /// The chat's microphone, with the reply box open and something in it: the words go in after that, and sending is still by hand.
  func testButtonInAnOpenReply() {
    launch()
    app.buttons["Box"].tap()
    at(0.42, 0.36).press(forDuration: 0.05, thenDragTo: at(0.58, 0.475))
    XCTAssertTrue(asked.waitForExistence(timeout: 5))
    app.webViews.buttons["Ask"].firstMatch.tap()
    let answer = app.staticTexts["answer"]
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH 'Answer 1:'"), evaluatedWith: answer)], timeout: 15)
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText("Tell me")
    mic.tap()
    waitFor(box, "Tell me Why is this. And how")
    shot("microphone in the chat")
    micOn.tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertEqual(box.value as? String, "Tell me Why is this. And how")
    XCTAssertTrue(answer.label.hasPrefix("Answer 1:"))
    app.webViews.buttons["Ask"].firstMatch.tap()
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH 'Answer 2:'"), evaluatedWith: answer)], timeout: 15)
  }

  /// Typing in the box while it listens ends it, and nothing heard later is put in.
  func testTypingStops() {
    launch(ear: Array(repeating: "word", count: 200).joined(separator: " "))
    speak()
    XCTAssertTrue(asked.waitForExistence(timeout: 5))
    sleep(1)
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    app.typeText("x")
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    let left = box.value as? String
    sleep(1)
    XCTAssertEqual(box.value as? String, left)
  }

  /// With the Text tool a new text on the page; ⌘ D again and it can be corrected; it is kept as any text.
  func testTextTool() {
    launch()
    tool("t", "text")
    speak()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    waitFor(field, "Why is this. And how")
    quiet()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    field.typeText("!")
    at(0.8, 0.25).tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["texts"].label.hasSuffix("Why is this. And how!"), app.staticTexts["texts"].label)
  }

  /// On a live deck: a note, which is not sent.
  func testLiveDeck() {
    launch(["-live"])
    key("v")
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    waitFor(note, "Why is this. And how")
    app.buttons["escape"].tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertEqual(note.value as? String, "Why is this. And how")
  }

  /// Leaving the paper ends it.
  func testLeavingStops() {
    launch()
    tool("v", "dictate")   // not ⌘ D: XCUITest leaves ⌘ down, and a tap with it selects a row of the library
    at(0.4, 0.6).tap()
    XCTAssertTrue(bar.waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 10))
    XCTAssertFalse(bar.exists)
  }

  // MARK: a finger's tap

  /// The Dictate tool: a tap puts a text there and listens, the next one stops, one more ends the text, and it is kept as any text. The
  /// finger's own choice wins over the tool.
  func testDictateTool() {
    launch()
    tool("v", "dictate")
    XCTAssertFalse(bar.exists)
    at(0.4, 0.6).tap()
    waitFor(field, "Why is this. And how")
    XCTAssertEqual(bar.label, "Listening…")
    XCTAssertFalse(asked.exists)
    shot("dictate tool")
    at(0.7, 0.3).tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    at(0.7, 0.3).tap()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["texts"].label.hasSuffix("Why is this. And how"), app.staticTexts["texts"].label)
    app.navigationBars.buttons["Tools"].tap()
    let item = app.buttons["Dictate (V)"]
    XCTAssertTrue(item.waitForExistence(timeout: 3))
    XCTAssertTrue(item.isSelected)
    shot("tools menu")

    launch(["-tap", "text"])
    tool("v", "dictate")
    at(0.4, 0.6).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertFalse(bar.exists)
  }

  /// Dictate: a tap puts a text there and listens, the next one stops. The Pencil still draws, and its pen stays picked.
  func testFingerDictatesPenDraws() {
    launch(["-tap", "dictate", "-fingerPencil"])
    tool("d", "pen")
    at(0.2, 0.55).press(forDuration: 0.1, thenDragTo: at(0.5, 0.55))
    wait(for: [expectation(for: NSPredicate(format: "label == '0 1'"), evaluatedWith: app.staticTexts["ink"])], timeout: 5)
    XCTAssertFalse(bar.exists)

    launch(["-tap", "dictate"])
    tool("d", "pen")
    at(0.3, 0.6).tap()
    waitFor(field, "Why is this. And how")
    XCTAssertFalse(asked.exists)
    at(0.3, 0.3).tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Why is this. And how")
    XCTAssertTrue(app.staticTexts["tool"].label.hasPrefix("pen"))
  }

  func testFingerDictatesIntoAText() {
    launch(["-tap", "dictate"])
    tool("t", "text")
    at(0.4, 0.5).tap()
    waitFor(field, "Why is this. And how")
    at(0.7, 0.3).tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Why is this. And how")
  }

  /// On a live deck Ask is a note.
  func testFingerAsksOnALiveDeck() {
    launch(["-live", "-tap", "ask"])
    at(0.5, 0.4).tap()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    XCTAssertFalse(bar.exists)
  }

  /// Ask opens the box without listening; two fingers hide and show the bars whatever one finger does.
  func testFingerAsksAndTwoFingersToggleBars() {
    launch(["-tap", "ask"])
    let find = app.navigationBars.buttons["Find"]
    let words = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Page 1.'")).firstMatch   // XCUITest finds no place on the whole page
    words.twoFingerTap()
    XCTAssertTrue(find.waitForNonExistence(timeout: 3) || !find.isHittable)
    XCTAssertFalse(asked.exists)
    words.twoFingerTap()
    XCTAssertTrue(find.waitForExistence(timeout: 3) && find.isHittable)
    at(0.5, 0.6).tap()
    XCTAssertTrue(asked.waitForExistence(timeout: 5))
    XCTAssertTrue(find.isHittable)
    XCTAssertFalse(bar.exists)
  }

  func testFingerTypes() {
    launch(["-tap", "text"])
    at(0.4, 0.5).tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertFalse(bar.exists)
  }

  /// Picked in Tools > Finger Tap, it is there after a relaunch.
  func testChoiceStays() {
    launch()
    app.navigationBars.buttons["Tools"].tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Finger Tap'")).firstMatch.tap()
    shot("finger tap menu")
    app.buttons["Ask"].firstMatch.tap()
    app.terminate()
    app.launchArguments = ["-library", "-ear", words]
    app.launch()
    app.staticTexts["Demo"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["tool"].waitForExistence(timeout: 10))
    sleep(2)
    at(0.5, 0.6).tap()
    XCTAssertTrue(asked.waitForExistence(timeout: 5))
  }

  /// Tools offers the languages.
  func testLanguages() {
    launch()
    app.navigationBars.buttons["Tools"].tap()
    app.buttons["Spoken Language"].tap()
    XCTAssertTrue(app.buttons["Hebrew"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["English"].isSelected)
    XCTAssertFalse(bar.exists)
  }
}
