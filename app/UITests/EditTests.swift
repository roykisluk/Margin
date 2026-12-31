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

  /// Send Marks has something to send. It is never disabled: its menu is there without marks too.
  var toSend: Bool { app.navigationBars.buttons["Send Marks"].value as? String != "Nothing to send" }

  func leaveAndReturn() {
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
    app.activate()
  }

  /// The document was changed elsewhere while Margin was in the background: the new build is there on coming back.
  func testComingBackGetsTheNewestVersion() {
    launch(["-document", "-changed"])
    wait("tool", "pen blue")
    wait("build", "Page 1")
    leaveAndReturn()
    wait("build", "Edited page 1")
    XCTAssertFalse(app.staticTexts["edit"].exists)
  }

  /// With no relay the last copy stays, and the card says so.
  func testComingBackWithoutTheRelaySaysSo() {
    launch(["-document", "-unreachable"])
    wait("tool", "pen blue")
    sleep(2)
    XCTAssertFalse(app.staticTexts["edit"].exists)
    leaveAndReturn()
    wait("edit", "The relay could not be reached, so this may not be the newest version.", 25)
    wait("build", "Page 1")
  }

  /// Send Marks can be held with nothing written: Get the Newest Version is in its menu.
  func testSendCanBeHeldWithoutMarks() {
    launch(["-document", "-changed"])
    wait("tool", "pen blue")
    XCTAssertFalse(toSend)
    let send = app.navigationBars.buttons["Send Marks"]
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "nothing to send"; a.lifetime = .keepAlways; add(a)
    send.tap()   // nothing to send: nothing happens
    XCTAssertFalse(app.staticTexts["edit"].waitForExistence(timeout: 2))
    send.press(forDuration: 1)
    let newest = app.buttons["Get the Newest Version"]
    XCTAssertTrue(newest.waitForExistence(timeout: 5))
    newest.tap()
    write()
    wait("ink", "0 1")
    XCTAssertTrue(toSend)
    let b = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); b.name = "marks to send"; b.lifetime = .keepAlways; add(b)
  }

  /// A document opens with the pen in hand; Send takes the marks, the new build comes in without them, Undo takes it back.
  func testSendAndUndo() {
    launch(["-document"])
    let send = app.navigationBars.buttons["Send Marks"]
    XCTAssertTrue(send.waitForExistence(timeout: 10))
    wait("tool", "pen blue")
    XCTAssertFalse(toSend)
    write()
    wait("ink", "0 1")
    XCTAssertTrue(toSend)
    send.tap()
    wait("edit", "Editing page 1…")
    wait("edit", "Edited the page.")
    XCTAssertEqual(app.staticTexts["ink"].label, "")
    XCTAssertFalse(toSend)
    app.buttons.matching(NSPredicate(format: "label == 'Undo'")).allElementsBoundByIndex.last!.tap()   // the first is the bar's
    wait("edit", "Undone.")
  }

  /// A tap on Claude's reply goes to where the marks were, and Return, there for half a minute, back to where the person was reading.
  func testReplyLeadsToTheMarks() {
    launch(["-document"])
    let place = app.staticTexts["place"], back = app.buttons["Return"], card = app.staticTexts["edit"]
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Send Marks"].tap()
    wait("edit", "Edited the page.")
    XCTAssertFalse(back.exists)
    app.navigationBars.buttons["Pages"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96)).tap()
    app.navigationBars.buttons["Pages"].tap()
    sleep(2)
    let reading = place.label
    XCTAssertFalse(reading.hasPrefix("0 "), reading)
    card.tap()
    XCTAssertTrue(back.waitForExistence(timeout: 3))
    sleep(1)
    XCTAssertTrue(place.label.hasPrefix("0 "), place.label)
    XCTAssertTrue(card.exists)
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "return"; a.lifetime = .keepAlways; add(a)
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 3))
    sleep(1)
    XCTAssertEqual(place.label, reading)
    card.tap()
    XCTAssertTrue(back.waitForExistence(timeout: 3))
    XCTAssertTrue(back.waitForNonExistence(timeout: 35))
    XCTAssertTrue(place.label.hasPrefix("0 "), place.label)
  }

  /// What Claude says is a card at the page's side. A swipe up, a scroll up or a middle click hides it and nothing more: the
  /// answer still comes, the same one twice too, and the edit stays in the column.
  func side(_ orientation: UIDeviceOrientation, _ args: [String]) {
    XCUIDevice.shared.orientation = orientation
    addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
    launch(["-document", "-wordy"] + args)
    wait("tool", "pen blue")
    let card = app.staticTexts["edit"], reply = NSPredicate(format: "label BEGINSWITH 'I moved the red square'")
    func edit(_ close: () -> Void, _ closeReply: () -> Void) {
      write()
      wait("ink", "0 1")
      app.navigationBars.buttons["Send Marks"].tap()
      wait("edit", "Editing page 1…")
      XCTAssertLessThan(card.frame.width, 200)
      close()
      XCTAssertTrue(card.waitForNonExistence(timeout: 2))
      wait(for: [expectation(for: reply, evaluatedWith: card)], timeout: 40)
      XCTAssertGreaterThan(card.frame.minX, app.frame.midX)
      XCTAssertLessThan(card.frame.maxY, app.frame.midY)
      XCTAssertTrue(app.buttons["Reply"].isHittable)
      let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "card"; a.lifetime = .keepAlways; add(a)
      closeReply()
      XCTAssertTrue(card.waitForNonExistence(timeout: 2))
    }
    let middle = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    func swipe() { middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -60))) }
    edit(swipe, swipe)
    if orientation == .portrait { edit({ card.scroll(byDeltaX: 0, deltaY: 400) }, { middleClick(card) }) } else { edit(swipe, swipe) }
    app.openList()
    XCTAssertTrue(app.staticTexts["Page 1 · Changed"].firstMatch.waitForExistence(timeout: 5))
  }
  func testCardOnASlide() { side(.landscapeLeft, ["-long", "-later"]) }
  func testCardOnAPage() { side(.portrait, ["-later"]) }

  /// XCUITest has no middle click of its own, only the private events its clicks are made of (upright iPad only).
  func middleClick(_ e: XCUIElement) {
    typealias Make = @convention(c) (AnyObject, Selector, CGPoint) -> NSObject
    typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double, Double) -> Void
    typealias Press = @convention(c) (AnyObject, Selector, UInt64, Double, UInt64) -> Void
    typealias Lift = @convention(c) (AnyObject, Selector, Double) -> Void
    typealias Send = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
    func new(_ name: String) -> NSObject { (NSClassFromString(name) as! NSObject.Type).perform(NSSelectorFromString("alloc"))!.takeUnretainedValue() as! NSObject }
    func call<T>(_ o: NSObject, _ s: String, _: T.Type) -> (T, Selector) { (unsafeBitCast(o.method(for: NSSelectorFromString(s)), to: T.self), NSSelectorFromString(s)) }
    let at = CGPoint(x: e.frame.midX, y: e.frame.midY)
    var path = new("XCPointerEventPath")
    let (make, m) = call(path, "initForMouseEventsAtLocation:", Make.self)
    path = make(path, m, at)
    let (move, v) = call(path, "moveMouseToPoint:atOffset:duration:", Move.self)
    move(path, v, at, 0, 0.1)
    let (press, p) = call(path, "pressButton:atOffset:clickCount:", Press.self)
    press(path, p, 3, 0.25, 1)   // 1 is the left button, 2 the right one
    let (lift, l) = call(path, "releaseButton:atOffset:clickCount:", Press.self)
    lift(path, l, 3, 0.35, 1)
    let record = new("XCSynthesizedEventRecord").perform(NSSelectorFromString("initWithName:"), with: "middle click")!.takeUnretainedValue() as! NSObject
    record.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
    let (send, s) = call(record, "synthesizeWithError:", Send.self)
    var error: NSError?
    XCTAssertTrue(send(record, s, &error), "\(String(describing: error))")
  }

  /// Types a text (T) where nothing is, with Esc at the end; the pen is in hand again.
  func type(_ text: String, _ x: Double, _ y: Double) {
    app.typeKey("t", modifierFlags: [])
    wait("tool", "text blue")
    app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    XCTAssertTrue(app.textViews["textBox"].waitForExistence(timeout: 5))
    app.textViews["textBox"].typeText(text)
    app.buttons["esc"].tap()
    XCTAssertTrue(app.textViews["textBox"].waitForNonExistence(timeout: 5))
    app.typeKey("d", modifierFlags: [])
    wait("tool", "pen blue")
  }

  func texts() -> [String] {
    app.staticTexts["texts"].label.split(separator: "\n").map { String($0.split(separator: " ", maxSplits: 5)[5]) }
  }

  /// A page with only a typed text is a marked one: Claude gets the words, and they go once acted on.
  func testTypedTextIsSent() {
    launch(["-document"])
    wait("tool", "pen blue")
    let send = app.navigationBars.buttons["Send Marks"]
    XCTAssertFalse(toSend)
    type("say it in words", 0.3, 0.6)
    XCTAssertTrue(toSend)
    send.tap()
    wait("editSent", "page 1: 0 strokes, texts: say it in words")
    wait("edit", "Edited the page.")
    XCTAssertEqual(texts(), [])
    XCTAssertFalse(toSend)
  }

  /// Struck-out words are a mark too: they go with the page, the picture shows the line, and it goes once acted on. A highlight
  /// is the person's own: it is not sent and stays.
  func testStrikethroughIsSent() {
    launch(["-document"])
    wait("tool", "pen blue")
    let send = app.navigationBars.buttons["Send Marks"], shown = app.staticTexts["highlights"]
    func over(_ key: String, _ y: Double) {
      app.typeKey(key, modifierFlags: [])
      sleep(1)
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: y)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y)))
      sleep(2)
    }
    over("h", 0.16)
    XCTAssertTrue(shown.label.hasSuffix("yellow 0"), shown.label)
    XCTAssertFalse(toSend)
    over("s", 0.19)
    XCTAssertTrue(shown.label.contains("strike"), shown.label)
    XCTAssertTrue(toSend)
    send.tap()
    wait("editSent", "page 1: 1 strokes, texts: ")
    wait("edit", "Edited the page.")
    XCTAssertFalse(shown.label.contains("strike"), shown.label)
    XCTAssertTrue(shown.label.hasSuffix("yellow 0"), shown.label)
    XCTAssertFalse(toSend)
  }

  /// Claude changed nothing: the line stays, and Undo takes it off the page's marks.
  func testStrikethroughStaysWhenNothingChanged() {
    launch(["-document", "-unsure"])
    wait("tool", "pen blue")
    app.typeKey("s", modifierFlags: [])
    sleep(1)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.16)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.16)))
    sleep(2)
    let send = app.navigationBars.buttons["Send Marks"]
    send.tap()
    wait("edit", "I changed nothing: which of the two do you mean?")
    XCTAssertTrue(app.staticTexts["highlights"].label.hasSuffix("strike"))
    XCTAssertTrue(toSend)
    app.navigationBars.buttons["Undo"].tap()
    sleep(1)
    XCTAssertEqual(app.staticTexts["highlights"].label, "")
    XCTAssertFalse(toSend)
  }

  /// Pen and text go together; what was typed after Send stays for the next time.
  func testTextTypedMeanwhileStays() {
    launch(["-document"])
    wait("tool", "pen blue")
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
    XCTAssertTrue(toSend)
  }

  /// Claude changed nothing: everything stays on the page.
  func testMarksStayWhenNothingChanged() {
    launch(["-document", "-unsure"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    type("this one", 0.3, 0.6)
    app.navigationBars.buttons["Send Marks"].tap()
    wait("edit", "I changed nothing: which of the two do you mean?")
    XCTAssertEqual(texts(), ["this one"])
    XCTAssertEqual(app.staticTexts["ink"].label, "0 1")
  }

  /// Marks a page with pen and text and sends it to a Claude that asks back.
  func ask() {
    launch(["-document", "-unsure"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    type("this one", 0.3, 0.6)
    app.navigationBars.buttons["Send Marks"].tap()
    wait("edit", unsure)
  }
  let unsure = "I changed nothing: which of the two do you mean?"

  /// Opened again from the library in a fresh launch, still with the stub relay.
  func reopen() {
    app.launchArguments = ["-library", "-stub"]
    app.launch()
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'edits Talks/labor/main.typ'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    wait("tool", "pen blue")
  }

  /// Reply on the bar opens the edit in the column; the answer typed there goes back with the same page, the same marks and
  /// what was said, and Claude makes the edit. It can be undone from there too.
  func testReplyGoesBackWithTheMarks() {
    ask()
    app.buttons["Reply"].tap()
    wait("talk", "user -: this one\nassistant unchanged: " + unsure)
    let box = app.webViews.textViews.firstMatch
    XCTAssertTrue(box.waitForExistence(timeout: 10))
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText("the first")
    sleep(1)   // XCUITest types as a hardware keyboard: the one on the screen leaves and comes back, and the button moves with it
    app.webViews.buttons["Reply"].firstMatch.tap()
    wait("editSent", "page 1: 1 strokes, texts: this one\nThe author and you about these marks, so far. This is not part of the page."
         + "\n\nYou answered: \(unsure)\n\nThe author replies now: the first")
    wait("talk", "user -: this one\nassistant unchanged: \(unsure)\nuser -: the first\nassistant done: Edited the page.")
    wait("ink", "")
    XCTAssertEqual(texts(), [])
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "talk"; a.lifetime = .keepAlways; add(a)

    app.webViews.buttons["Undo"].firstMatch.tap()
    XCTAssertTrue(app.webViews.buttons["Undone"].waitForExistence(timeout: 15))
    app.webViews.buttons["Back to questions"].tap()
    XCTAssertTrue(app.staticTexts["Page 1 · Undone"].waitForExistence(timeout: 5))
    sleep(1)
    let b = XCTAttachment(screenshot: app.screenshot()); b.name = "edits"; b.lifetime = .keepAlways; add(b)
  }

  /// The column on the iPad with the screen's own keyboard: edits and questions listed, a reply typed and sent in sight, Undo, and
  /// closed again.
  func column(_ name: String, _ way: UIDeviceOrientation, from x: Double = 300, _ args: [String] = []) {
    XCUIDevice.shared.orientation = way
    defer { XCUIDevice.shared.orientation = .portrait }
    launch(["-document", "-unsure", "-mark"] + args)
    func shot(_ part: String) { sleep(1); let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "\(name)-\(part)"; a.lifetime = .keepAlways; add(a) }
    wait("tool", "pen blue")
    sleep(2)
    app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 320))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x + 150, dy: 330)))
    wait("ink", "0 1")
    app.navigationBars.buttons["Send Marks"].tap()
    wait("edit", unsure)
    let open = app.navigationBars.buttons["Chat"], side = app.tables["sidebar"]
    XCTAssertTrue(open.isHittable)
    app.openList()
    let row = side.staticTexts["Page 1 · Nothing changed"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    XCTAssertTrue(side.staticTexts["What is the square?"].isHittable)
    shot("list")
    row.tap()
    let box = app.webViews.textViews.firstMatch, keys = app.keyboards.firstMatch
    XCTAssertTrue(box.waitForExistence(timeout: 10))
    sleep(1)
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    XCTAssertTrue(keys.waitForExistence(timeout: 5))
    box.typeText("the first")
    shot("reply")
    // the whole keyboard, not the bar that comes with a hardware one
    XCTAssertGreaterThan(keys.frame.height, 150, "simctl spawn <id> defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO")
    XCTAssertLessThanOrEqual(box.frame.maxY, keys.frame.minY)
    XCTAssertTrue(app.webViews.staticTexts[unsure].isHittable)   // what is being answered
    XCTAssertTrue(app.webViews.buttons["Back to questions"].isHittable)
    app.webViews.buttons["Reply"].firstMatch.tap()
    wait("talk", "user -: \nassistant unchanged: \(unsure)\nuser -: the first\nassistant done: Edited the page.")
    app.webViews.buttons["Undo"].firstMatch.tap()
    XCTAssertTrue(app.webViews.buttons["Undone"].waitForExistence(timeout: 15))
    app.webViews.buttons["Back to questions"].tap()
    XCTAssertTrue(side.staticTexts["Page 1 · Undone"].waitForExistence(timeout: 5))
    shot("undone")
    open.tap()
    XCTAssertTrue(side.waitForNonExistence(timeout: 5))
  }
  func testColumnLandscape() { column("landscape", .landscapeLeft) }
  func testColumnPortrait() { column("portrait", .portrait) }
  func testColumnCompact() { column("compact", .portrait, from: 110, ["-compact"]) }

  /// "same" on the next page: Claude gets the earlier page's marks with it, and what became of them, though they have left that page.
  func testNoteThatLeansOnThePageBefore() {
    launch(["-document"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    type("half as long", 0.3, 0.55)
    type("same", 0.3, 0.85)
    XCTAssertEqual(app.staticTexts["texts"].label.split(separator: "\n").map { $0.prefix(1) }.sorted(), ["0", "1"])   // one on each page, in no fixed order
    app.navigationBars.buttons["Send Marks"].tap()
    wait("editSent", "page 1: 1 strokes, texts: half as long")
    wait("editSent", "page 2: 0 strokes, texts: same\nPage 1, with the author's marks:\nYou changed that page: Edited the page.")
    wait("ink", "")
  }

  // MARK: the ask box

  /// A box around page 1's red square, and words typed for it.
  func box(_ words: String) {
    app.navigationBars.buttons["Box"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.36))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.475)))
    XCTAssertTrue(app.webViews.staticTexts["The marked area on p. 1"].waitForExistence(timeout: 5))
    say(words)
  }

  func say(_ words: String) {
    let box = app.webViews.textViews.firstMatch
    XCTAssertTrue(box.waitForExistence(timeout: 10))
    box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    wait(for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: box)], timeout: 5)
    box.typeText(words)
    sleep(1)   // as in `testReplyGoesBackWithTheMarks`
    // a letter typed while the keyboard comes back can be lost on its way to the app
    if let had = box.value as? String, had != words, words.hasPrefix(had) { box.typeText(String(words.dropFirst(had.count))); sleep(1) }
  }

  func waitSent(_ part: String, _ seconds: TimeInterval = 15) {
    wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", part), evaluatedWith: app.staticTexts["editSent"])], timeout: seconds)
  }

  func shot(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

  /// On a document, what is typed for a box is an edit. The pen's marks on that page are not part of it and stay.
  func testBoxEditsTheDocument() {
    launch(["-document"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    box("shorter")
    shot("box")
    app.webViews.buttons["Send"].firstMatch.tap()
    waitSent("page 1: a box\nThe author and you about the blue box")
    waitSent("The author writes: shorter\n\nIf this is a question")
    wait("talk", "user -: shorter\nassistant done: Edited the page.")
    XCTAssertEqual(app.staticTexts["ink"].label, "0 1")
    XCTAssertTrue(toSend)
    XCTAssertEqual(app.staticTexts["marks"].label, "")   // not a question
    shot("box-done")
    app.webViews.buttons["Undo"].firstMatch.tap()
    XCTAssertTrue(app.webViews.buttons["Undone"].waitForExistence(timeout: 15))
  }

  /// "Only Ask" asks as in any paper; from its answer "Change the File" makes an edit that knows what was said.
  func testOnlyAskThenChangeTheFile() {
    launch(["-document"])
    wait("tool", "pen blue")
    box("why")
    app.webViews.buttons["Only Ask"].tap()
    wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH 'Answer 1:' AND NOT label ENDSWITH '[incomplete]'"),
                           evaluatedWith: app.staticTexts["answer"])], timeout: 20)
    XCTAssertEqual(app.staticTexts["editSent"].label, "")
    say("then change it")
    shot("only-ask")
    app.webViews.buttons["Change the File"].tap()
    waitSent("The author wrote: why\n\nYou answered: Answer 1:")
    waitSent("The author replies now: then change it")
    wait("edit", "Edited the page.")
  }

  /// A page with an edit under way: the words wait in sight, and go once it is done.
  func testBoxWaitsForABusyPage() {
    launch(["-document", "-later"])
    wait("tool", "pen blue")
    type("first", 0.3, 0.6)
    app.navigationBars.buttons["Send Marks"].tap()
    wait("editSent", "page 1: 0 strokes, texts: first")
    box("second")
    app.webViews.buttons["Send"].firstMatch.tap()
    wait("talk", "user -: second")
    wait("edit", "Editing page 1… · 1 more waiting")
    XCTAssertEqual(app.staticTexts["editSent"].label, "page 1: 0 strokes, texts: first")
    waitSent("The author writes: second", 40)
    wait("talk", "user -: second\nassistant done: Undone.", 40)   // the stub's second edit is an undo
  }

  /// An edit that failed keeps what was typed, and sends it again.
  func testFailedBoxKeepsItsWords() {
    launch(["-document", "-fails"])
    wait("tool", "pen blue")
    box("shorter")
    app.webViews.buttons["Send"].firstMatch.tap()
    wait("edit", "It did not build.")
    wait("talk", "user -: shorter\nassistant failed: It did not build.")
    app.buttons["Send Again"].tap()
    waitSent("The author replies now: shorter")
    wait("talk", "user -: shorter\nassistant failed: It did not build.\nuser -: shorter\nassistant done: Edited the page.")
  }

  /// The conversation is kept with the document.
  func testTalkIsThereAfterARelaunch() {
    ask()
    app.terminate()
    reopen()
    app.openList()
    let row = app.staticTexts["Page 1 · Nothing changed"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    wait("talk", "user -: this one\nassistant unchanged: " + unsure)
    XCTAssertEqual(texts(), ["this one"])
    wait("ink", "0 1")
  }

  /// Closed in the middle of an edit: the answer is asked for when the document is open again, and the marks go.
  func testClosedDuringAnEdit() {
    launch(["-document", "-slow"])
    wait("tool", "pen blue")
    type("shorter", 0.3, 0.6)
    app.navigationBars.buttons["Send Marks"].tap()
    wait("editSent", "page 1: 0 strokes, texts: shorter")
    app.terminate()
    reopen()
    wait("edit", "Edited the page.")
    XCTAssertEqual(texts(), [])
    app.openList()
    XCTAssertTrue(app.staticTexts["Page 1 · Changed"].waitForExistence(timeout: 5))
  }

  /// No Send needed: turning the page sends the marks of the page left.
  func testTurningThePageSends() {
    launch(["-document"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Pages"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 60, dy: -58)).tap()   // the last of the three
    wait("edit", "Edited the page.")
    XCTAssertEqual(app.staticTexts["ink"].label, "")
  }

  /// Send Changes Automatically off: a turned page keeps its marks, and ⌘ Return sends them.
  func testMarksWaitForTheirKey() {
    launch(["-document", "-editAuto", "NO"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Pages"].tap()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 60, dy: -58)).tap()
    sleep(4)
    XCTAssertFalse(app.staticTexts["edit"].exists)
    XCTAssertTrue(toSend)
    app.typeKey("\n", modifierFlags: .command)
    wait("edit", "Edited the page.")
    XCTAssertFalse(toSend)
  }

  /// ⌘ Return also sends a text that is still being typed.
  func testKeySendsWhileTyping() {
    launch(["-document"])
    wait("tool", "pen blue")
    app.typeKey("t", modifierFlags: [])
    wait("tool", "text blue")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
    let field = app.textViews["textBox"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.typeText("shorter")
    app.typeKey("\n", modifierFlags: .command)
    wait("edit", "Edited the page.")
    XCTAssertTrue(app.staticTexts["editSent"].label.contains("texts: shorter"), app.staticTexts["editSent"].label)
  }

  /// Back to the library sends too, and the edit is finished there: opened again, the page is without its marks.
  func testLeavingSends() {
    launch(["-document"])
    wait("tool", "pen blue")
    write()
    wait("ink", "0 1")
    app.navigationBars.buttons["Library"].tap()
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'edits Talks/labor/main.typ'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    sleep(5)   // the stub's edit takes about 2 s; nothing in the library shows it
    row.tap()
    wait("tool", "pen blue")
    wait("ink", "")
    XCTAssertFalse(toSend)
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
