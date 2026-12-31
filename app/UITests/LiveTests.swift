import XCTest

/// Live slides on a stand-in folder (`-live`): nearly invisible buttons do what the plugin and Claude would.
final class LiveTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() { continueAfterFailure = false }

  func launch(_ args: [String] = []) {
    app.launchArguments = ["-demo", "-stub", "-live"] + args
    app.launch()
    XCTAssertTrue(app.buttons["build"].waitForExistence(timeout: 10))
  }

  func wait(_ id: String, _ format: String, _ value: String, _ seconds: TimeInterval = 10) {
    let e = expectation(for: NSPredicate(format: "label \(format) %@", value), evaluatedWith: app.staticTexts[id])
    wait(for: [e], timeout: seconds)
  }

  /// "page y scale", from page 0.
  func place() -> [Double] { app.staticTexts["place"].label.split(separator: " ").compactMap { Double($0) } }

  /// A build with a page put in front: the same page stays in view, as far down and as large.
  func testBuildKeepsPlace() {
    launch(["-turned", "-zoom"])
    wait("place", "BEGINSWITH", "1 ")
    sleep(2)   // the zoom comes a second after the start, and the place is written a moment after it
    let before = place()
    XCTAssertGreaterThan(before[2], 0)
    app.buttons["build"].tap()
    wait("place", "BEGINSWITH", "2 ")
    sleep(1)
    let after = place()
    XCTAssertEqual(after[1], before[1], accuracy: 2)
    XCTAssertEqual(after[2], before[2], accuracy: 0.01)
  }

  func testQuietSession() {
    launch()
    XCTAssertFalse(app.staticTexts["edit"].exists)
    app.buttons["quiet"].tap()
    wait("edit", "==", "Claude is not listening. Marks wait here.", 15)
    let c = app.staticTexts["edit"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -60)))
    XCTAssertTrue(app.staticTexts["edit"].waitForNonExistence(timeout: 2))
    sleep(5)   // the deck looks again every second; what was closed stays away while it is the same
    XCTAssertFalse(app.staticTexts["edit"].exists)
  }

  func testListed() {
    launch()
    app.navigationBars.buttons["Library"].tap()
    let edit = app.navigationBars.buttons["Edit a Document"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    let live = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'talk'")).firstMatch
    let relays = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'labor'")).firstMatch
    XCTAssertTrue(live.waitForExistence(timeout: 5))
    XCTAssertTrue(relays.waitForExistence(timeout: 5))
    XCTAssertLessThan(live.frame.minY, relays.frame.minY)
    live.tap()
    wait("place", "BEGINSWITH", "0 ")
  }

  // MARK: shapes, notes and bubbles

  func key(_ k: String, _ m: XCUIElement.KeyModifierFlags = []) { app.typeKey(k, modifierFlags: m) }
  func enter() { key("\n") }        // XCUITest's own Return, Enter and Esc keys do not reach an iPad app
  func escape() { app.buttons["escape"].tap() }   // runs the Esc command of whatever has the keys

  func drag(_ a: CGVector = CGVector(dx: 0.3, dy: 0.35), _ b: CGVector = CGVector(dx: 0.6, dy: 0.45)) {
    app.coordinate(withNormalizedOffset: a).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: b))
  }

  var note: XCUIElement { app.textViews["liveNote"] }

  /// "page shape state x y dot|shape" for each mark; x and y are its bubble's middle.
  func marks() -> [[String]] {
    app.staticTexts["liveMarks"].label.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
  }

  /// What the person wrote, as the mark files have it: one line per message, "mark|message".
  func messages() -> [String] { app.staticTexts["liveMessages"].label.split(separator: "\n").map(String.init) }

  func tapBubble() {
    let m = marks()[0]
    app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: Double(m[3])!, dy: Double(m[4])!)).tap()
  }

  func testKeysPickShapes() {
    launch()
    wait("liveTool", "==", "none")
    for (k, shape) in [("a", "arrow"), ("l", "line"), ("d", "draw"), ("c", "circle"), ("b", "box")] {
      key(k)
      wait("liveTool", "==", shape)
    }
    escape()
    wait("liveTool", "==", "none")
    for (k, tool) in [("t", "text"), ("h", "highlight"), ("s", "strike"), ("e", "eraser"), ("k", "laser")] {
      key(k)
      wait("tool", "BEGINSWITH", tool)
      wait("liveTool", "==", "none")
    }
    escape()
    wait("tool", "BEGINSWITH", "ask")
  }

  func testLettersInANote() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("a bad call")
    XCTAssertEqual(app.staticTexts["liveTool"].label, "box")
    enter()
    wait("liveMessages", "ENDSWITH", "|a bad call")
    XCTAssertEqual(marks().map { Array($0[0...2]) }, [["0", "box", "waiting"]])
  }

  func testEnterAndEscape() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("one")
    key("\n", .shift)
    note.typeText("two")
    enter()
    wait("liveMessages", "ENDSWITH", "|one⏎two")
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    drag(CGVector(dx: 0.3, dy: 0.6), CGVector(dx: 0.6, dy: 0.7))
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("no")
    escape()
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    XCTAssertEqual(marks().count, 1)
    XCTAssertEqual(app.staticTexts["liveTool"].label, "box")   // the first Esc ends the note only
    drag(CGVector(dx: 0.3, dy: 0.6), CGVector(dx: 0.6, dy: 0.7))
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()   // an empty note is sent as it is
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    XCTAssertEqual(messages().count, 2)
  }

  /// Send Changes Automatically off: Return and another drag keep a note, ⌘ Return sends them all, the open one too.
  func testKeptNotes() {
    launch(["-editAuto", "NO"])
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("one")
    enter()
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    drag(CGVector(dx: 0.3, dy: 0.6), CGVector(dx: 0.6, dy: 0.7))
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("two")
    XCTAssertEqual(marks().map { $0[2] }, ["held", "draft"])
    XCTAssertEqual(messages(), [])
    let a = XCTAttachment(screenshot: app.screenshot()); a.name = "kept"; a.lifetime = .keepAlways; add(a)
    key("\n", .command)
    XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    XCTAssertEqual(Set(messages().map { $0.split(separator: "|").last! }), ["one", "two"])
    XCTAssertEqual(marks().map { $0[2] }, ["waiting", "waiting"])
  }

  func testDrawTakesSeveralStrokes() {
    launch()
    key("d")
    drag()
    drag(CGVector(dx: 0.3, dy: 0.5), CGVector(dx: 0.6, dy: 0.5))
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()
    wait("liveMarks", "BEGINSWITH", "0 draw waiting")
    XCTAssertEqual(marks().count, 1)
    XCTAssertEqual(app.staticTexts["liveStrokes"].label, "2")
  }

  func testBuildWhileTyping() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("keep ")
    app.buttons["build"].tap()
    sleep(2)
    XCTAssertTrue(app.staticTexts["place"].label.hasPrefix("0 "))   // the new build waits
    note.typeText("this")
    enter()
    wait("place", "BEGINSWITH", "1 ")
    wait("liveMarks", "BEGINSWITH", "1 box waiting")
    XCTAssertEqual(messages().map { $0.split(separator: "|")[1] }, ["keep this"])
  }

  func testBubble() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("is this clear?")
    enter()
    wait("liveMarks", "BEGINSWITH", "0 box waiting")
    app.buttons["answer"].tap()
    wait("liveMarks", "BEGINSWITH", "0 box answer")
    XCTAssertEqual(marks()[0][5], "shape")
    tapBubble()
    let thread = app.textViews["liveThread"]
    XCTAssertTrue(thread.waitForExistence(timeout: 5))
    XCTAssertTrue((thread.value as? String ?? "").contains("Yes, it is."))
    XCTAssertGreaterThan(thread.frame.height, 75)   // the stand-in's answer takes three lines, and all of them show
    let field = app.textViews["liveReply"]
    field.tap()
    field.typeText("then cut it")
    XCTAssertEqual(app.staticTexts["liveTool"].label, "box")
    enter()
    wait("liveMessages", "ENDSWITH", "|then cut it")
    XCTAssertEqual(messages().count, 2)
    app.buttons["done"].tap()
    wait("liveMarks", "BEGINSWITH", "0 box done")
    escape()   // the bubble closes, and the shape goes
    wait("liveMarks", "ENDSWITH", "dot")
    tapBubble()
    wait("liveMarks", "ENDSWITH", "shape")
    app.buttons["Undo Change"].tap()
    wait("liveMessages", "ENDSWITH", "|Undo this change.")
  }

  func testFailedMarkIsSentAgain() {
    launch()
    key("a")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()
    wait("liveMarks", "BEGINSWITH", "0 arrow waiting")
    app.buttons["fail"].tap()
    wait("liveMarks", "BEGINSWITH", "0 arrow failed")
    tapBubble()
    app.buttons["Send Again"].tap()
    wait("liveMarks", "BEGINSWITH", "0 arrow waiting")
    XCTAssertEqual(messages().count, 2)
    tapBubble()
    app.buttons["Clear"].tap()
    wait("liveMarks", "==", "")
  }

  /// With no shape picked a drag scrolls and a held finger selects, as in a paper; Ask Claude then makes a mark.
  func testAskOnASelection() {
    launch()
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.16)).press(forDuration: 1)
    let ask = app.menuItems["Ask Claude"].firstMatch.exists ? app.menuItems["Ask Claude"].firstMatch : app.buttons["Ask Claude"].firstMatch
    XCTAssertTrue(ask.waitForExistence(timeout: 5))
    ask.tap()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("what is this?")
    enter()
    wait("liveMarks", "BEGINSWITH", "0 text waiting")
  }

  func testChangedPartsLightUp() {
    launch()
    XCTAssertEqual(app.staticTexts["liveLit"].label, "0")
    app.buttons["editPage"].tap()
    let lit = expectation(for: NSPredicate(format: "label != '0'"), evaluatedWith: app.staticTexts["liveLit"])
    wait(for: [lit], timeout: 5)
    wait("liveLit", "==", "0", 5)
  }

  func library() { app.navigationBars.buttons["Library"].tap() }
  func reopen() {
    let row = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'live slides'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    XCTAssertTrue(app.buttons["build"].waitForExistence(timeout: 5))
  }

  /// A page put in front while the deck was closed: the mark and the place are on their page when it opens again.
  func testBuildWhileAway() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()
    wait("liveMarks", "BEGINSWITH", "0 box waiting")
    app.buttons["buildLater"].tap()
    library()
    sleep(4)
    reopen()
    wait("liveMarks", "BEGINSWITH", "1 box waiting")
    wait("place", "BEGINSWITH", "1 ")
  }

  /// Nothing typed is lost: a reply waits in its bubble, and a note is sent on leaving, as when another shape is drawn.
  func testTypedTextIsKept() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()
    wait("liveMarks", "BEGINSWITH", "0 box waiting")
    app.buttons["done"].tap()
    wait("liveMarks", "BEGINSWITH", "0 box done")
    tapBubble()
    let field = app.textViews["liveReply"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("half a rep")
    app.buttons["stop"].tap()   // live mode ends: this one is being answered, so it stays
    sleep(1)
    XCTAssertEqual(field.value as? String, "half a rep")
    escape()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    wait("liveMarks", "==", "")   // done, and closed now
    drag(CGVector(dx: 0.3, dy: 0.6), CGVector(dx: 0.6, dy: 0.7))
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("almost")
    library()
    reopen()
    wait("liveMessages", "ENDSWITH", "|almost")
  }

  func testUnsentReplyComesBack() {
    launch()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    enter()
    wait("liveMarks", "BEGINSWITH", "0 box waiting")
    tapBubble()
    let field = app.textViews["liveReply"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("half")
    escape()
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    tapBubble()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "half")
  }

  func testLettersInFind() {
    launch()
    app.navigationBars.buttons["Find"].tap()
    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("abc")
    key("d")
    XCTAssertEqual(field.value as? String, "abcd")
    XCTAssertEqual(app.staticTexts["liveTool"].label, "none")
  }

  /// A deck that has never built says why, and opens by itself once it does.
  func testNeverBuilt() {
    launch(["-unbuilt"])
    wait("note", "CONTAINS", "unclosed delimiter")
    app.buttons["firstBuild"].tap()
    wait("place", "BEGINSWITH", "0 ")
    XCTAssertFalse(app.staticTexts["note"].isHittable)
    key("b")
    wait("liveTool", "==", "box")
  }

  /// A mark that could not be saved says so, is there when the deck is opened again, and is saved as soon as it can be.
  func testUnsavedMarkIsKept() {
    launch()
    app.buttons["lock"].tap()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("keep me")
    enter()
    wait("edit", "BEGINSWITH", "A mark is not saved yet")
    library()
    reopen()
    wait("liveMarks", "BEGINSWITH", "0 box waiting")
    XCTAssertEqual(messages(), [])
    app.buttons["unlock"].tap()
    wait("liveMessages", "ENDSWITH", "|keep me")
    let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["edit"])
    wait(for: [gone], timeout: 5)
  }

  /// And with the deck closed, too.
  func testUnsavedMarkIsSavedWhileAway() {
    launch()
    app.buttons["lock"].tap()
    key("b")
    drag()
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("keep me")
    enter()
    wait("edit", "BEGINSWITH", "A mark is not saved yet")
    app.buttons["unlockLater"].tap()   // in 2 s, for 2 s
    library()
    sleep(6)
    reopen()
    wait("liveMessages", "ENDSWITH", "|keep me")
  }
}
