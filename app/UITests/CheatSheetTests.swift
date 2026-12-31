import XCTest

/// The cheat sheet says only what is true: the letters and the ⌘ keys it lists are pressed here, and must do what it says.
/// (Return, ⇧ Return and Esc on a live deck come from the table that makes the key commands; `LiveTests` presses them.)
final class CheatSheetTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() { continueAfterFailure = false }

  var button: XCUIElement { app.navigationBars.buttons["Cheat Sheet"] }
  var rows: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "cheat") }

  func launch(_ args: [String] = []) {
    app.launchArguments = ["-demo", "-stub", "-ear", "one two"] + args   // the microphone's stand-in
    app.launch()
    XCTAssertTrue(button.waitForExistence(timeout: 10))
  }

  /// The rows of the open sheet: key and meaning.
  func read() -> [(key: String, what: String)] {
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    return rows.allElementsBoundByIndex.map {
      let p = $0.label.components(separatedBy: ": ")
      return (p[0], p.dropFirst().joined(separator: ": "))
    }
  }

  func shut() {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.95)).tap()   // outside it
    XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 5))
  }

  func liveTool(_ shape: String) {
    let e = expectation(for: NSPredicate(format: "label == %@", shape), evaluatedWith: app.staticTexts["liveTool"])
    wait(for: [e], timeout: 5)
  }

  /// Every letter the sheet lists picks the shape it names; while the sheet is open letters do nothing, after it they work
  /// again, and so does Esc.
  func testLettersPickTheShapesListed() {
    launch(["-live"])
    app.typeKey("c", modifierFlags: [])
    liveTool("circle")
    button.tap()
    let letters = read().filter { $0.key.count == 1 }
    XCTAssertEqual(letters.count, 5)
    app.typeKey("a", modifierFlags: [])
    sleep(1)
    XCTAssertEqual(app.staticTexts["liveTool"].label, "circle")
    shut()
    for (key, what) in letters {
      app.typeKey(key.lowercased(), modifierFlags: [])
      liveTool(what.lowercased())
    }
    app.buttons["escape"].tap()
    liveTool("none")
  }

  /// A note half written when the sheet opens has the keys again after it.
  func testNoteKeepsTheKeys() {
    launch(["-live"])
    app.typeKey("b", modifierFlags: [])
    liveTool("box")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
    let note = app.textViews["liveNote"]
    XCTAssertTrue(note.waitForExistence(timeout: 5))
    note.typeText("one")
    button.tap()
    _ = read()
    shut()
    XCTAssertTrue(note.exists)
    app.typeText(" two")
    XCTAssertEqual(note.value as? String, "one two")
  }

  /// In a paper on an iPad: nothing of live slides; every letter listed picks what it is listed with, and each ⌘ key listed has
  /// a check here.
  func testKeysInAPaper() {
    launch(["-fingerPencil"])
    button.tap()
    let all = read()
    XCTAssertFalse(all.contains { $0.key.count == 1 })
    shut()
    let letters = all.compactMap { $0.key.wholeMatch(of: /(.+) \(([A-Z])\)/)?.output }
    XCTAssertEqual(letters.count, 11)
    for (_, name, key) in letters {
      app.typeKey(key.lowercased(), modifierFlags: [])
      usleep(500_000)
      let shape = app.staticTexts["liveTool"].label, tool = app.staticTexts["tool"].label
      XCTAssertTrue(shape == name.lowercased() || shape == "none" && name.lowercased().hasPrefix(tool.split(separator: " ")[0]), "\(key): \(tool), \(shape)")
    }
    app.buttons["esc"].tap()
    XCTAssertTrue(app.staticTexts["tool"].label.hasPrefix("ask"))
    /// Presses until it has worked, four times at most: XCUITest's first ⌘ keys to an app it launched again never arrive
    /// (seen: Margin has the keys, and `find` is not called).
    func press(_ k: String, _ m: XCUIElement.KeyModifierFlags = .command, until done: () -> Bool) {
      for _ in 0..<4 {
        app.typeKey(k, modifierFlags: m)
        sleep(2)
        if done() { return }
      }
      XCTFail("\(k) did nothing")
    }
    func shown(_ label: String) -> Bool {
      app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch.exists
    }
    func find() {
      press("f") { app.searchFields.firstMatch.exists }
      app.typeText("discount")
      sleep(1)
      XCTAssertTrue(shown("1 of 3"))
    }
    var ink: String { app.staticTexts["ink"].label }
    var scale: String { app.staticTexts["place"].label.split(separator: " ").last.map(String.init) ?? "" }   // 0.00 at fit width
    var place: String { app.staticTexts["place"].label }
    func line() {
      app.typeKey("l", modifierFlags: [])
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.55))
        .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
      sleep(1)
      XCTAssertEqual(ink, "0 1")
    }
    let checks: [String: () -> Void] = [   // each in a PDF just opened: no key may need something selected first
      "⌘ F": { find() },
      "⌘ G": { find(); press("g") { shown("2 of 3") } },
      "⇧ ⌘ G": { find(); press("g", [.command, .shift]) { shown("3 of 3") } },
      "⌘ +": { press("+") { !scale.isEmpty && scale != "0.00" } },
      "⌘ -": { press("-") { !scale.isEmpty && scale != "0.00" } },
      "⌘ 0": { press("+") { scale != "0.00" }; press("0") { scale == "0.00" } },
      "⌘ 1": { press("2") { place == "0 0 0.00" }; press("1") { place == "0 0 0.00" } },   // what they do: `ReadingTests.testSlideMode`
      "⌘ 2": { press("2") { place == "0 0 0.00" } },
      "⌘ C": { [self] in
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.16)).press(forDuration: 1)
        let before = UIPasteboard.general.changeCount
        press("c") { UIPasteboard.general.changeCount > before }
      },
      "⌘ Z": { line(); press("z") { ink.isEmpty } },
      "⇧ ⌘ Z": { line(); press("z") { ink.isEmpty }; press("z", [.command, .shift]) { ink == "0 1" } },
      "⌘ D": { [self] in press("d") { app.staticTexts["dictation"].exists } },
      "⌘ ?": { [self] in   // the system opens its Help menu, where the sheet is
        let item = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Cheat Sheet"]
        press("?") { item.exists }
        item.tap()
        _ = read()
      },
    ]
    let keys = all.map(\.key).filter { $0.contains("⌘") }
    XCTAssertEqual(Set(keys), Set(checks.keys), "each ⌘ key listed has a check here")
    for k in keys {
      launch(k == "⌘ C" ? [] : ["-fingerPencil"])
      sleep(1)
      checks[k]!()
    }
  }

  func testFromTheLibrary() {
    app.launchArguments = ["-demo", "-stub"]
    app.launch()
    app.navigationBars.buttons["Library"].tap()
    XCTAssertTrue(app.navigationBars.buttons["Settings"].waitForExistence(timeout: 5))
    button.tap()
    XCTAssertFalse(read().isEmpty)
    shut()
  }
}
