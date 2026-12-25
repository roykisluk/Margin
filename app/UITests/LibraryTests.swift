import XCTest

/// The library the app starts on: rename, a new folder, both kept across launches; Name sorting.
final class LibraryTests: XCTestCase {
  func testRenameAndFolderSurviveRelaunch() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-nodrag"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))   // -demo opens the reader over the library
    app.navigationBars.buttons["Library"].tap()

    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Rename"].tap()
    let field = app.alerts.textFields.firstMatch
    field.clearAndType("Growth notes")
    sleep(1)   // the keyboard on the screen leaves and comes back, and the alert moves with it (see `EditTests`)
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["Growth notes"].waitForExistence(timeout: 3))

    app.staticTexts["Growth notes"].press(forDuration: 1)
    app.buttons["Move to"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Macro")
    sleep(1)
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["Macro"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts["Growth notes"].exists)   // it went into the folder

    app.terminate()
    app.launchArguments = ["-library"]
    app.launch()
    app.staticTexts["Macro"].tap()
    XCTAssertTrue(app.staticTexts["Growth notes"].waitForExistence(timeout: 3))
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "folder"; shot.lifetime = .keepAlways; add(shot)
    app.staticTexts["Growth notes"].tap()
    XCTAssertTrue(app.navigationBars["Growth notes"].waitForExistence(timeout: 5))   // the reader takes the new name
  }

  /// Pin from the paper's menu shows a pin, kept across launches; Unpin takes it away.
  func testPin() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-nodrag"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Pin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForExistence(timeout: 3))

    app.terminate()
    app.launchArguments = ["-library", "-nodrag"]
    app.launch()
    XCTAssertTrue(app.images["Pinned"].waitForExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "pinned"; shot.lifetime = .keepAlways; add(shot)
    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Unpin"].tap()
    XCTAssertFalse(app.images["Pinned"].waitForExistence(timeout: 2))
  }

  /// The sheet of documents (the stub relay's): by folder, the archive's only with Show All or a search, and one opens to edit.
  func testFindDocument() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    app.navigationBars.buttons["Edit a Document"].tap()
    let row = { (name: String) in app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ", ")).firstMatch }
    XCTAssertTrue(row("syllabus").waitForExistence(timeout: 5))
    XCTAssertTrue(row("syllabus").label.hasSuffix("LaTeX"))
    XCTAssertTrue(row("labor").label.hasSuffix("Typst"))
    XCTAssertFalse(row("growth").exists)
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "documents"; shot.lifetime = .keepAlways; add(shot)
    let all = app.switches["Show All"].firstMatch
    all.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    XCTAssertTrue(row("growth").waitForExistence(timeout: 3))
    all.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    XCTAssertTrue(row("growth").waitForNonExistence(timeout: 3))

    let field = app.searchFields.firstMatch
    field.tap()
    field.typeText("arch gro")   // words of its path
    XCTAssertTrue(row("growth").waitForExistence(timeout: 3))
    XCTAssertFalse(row("labor").exists)
    row("growth").tap()
    XCTAssertTrue(app.navigationBars.buttons["Send Marks"].waitForExistence(timeout: 10))
  }

  /// The library with "Demo" in it and these documents of the stub relay's.
  func papers(_ documents: [String]) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    for d in documents {
      app.navigationBars.buttons["Edit a Document"].tap()
      let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", d + ", ")).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 5))
      row.tap()
      XCTAssertTrue(app.navigationBars.buttons["Send Marks"].waitForExistence(timeout: 10))
      app.navigationBars.buttons["Library"].tap()
      XCTAssertTrue(app.staticTexts[d].waitForExistence(timeout: 5))
    }
    return app
  }

  /// Two chosen papers go into a new folder together; there, two are removed after one question.
  func testSelectSeveralMoveAndRemove() {
    let app = papers(["syllabus"]), bar = app.navigationBars.firstMatch
    bar.buttons["Select"].tap()
    XCTAssertTrue(bar.buttons["Done"].waitForExistence(timeout: 3))
    XCTAssertFalse(bar.buttons["Move to"].isEnabled)
    app.staticTexts["Demo"].tap()
    app.staticTexts["syllabus"].tap()
    XCTAssertTrue(bar.buttons["Move to"].isEnabled)
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "select"; shot.lifetime = .keepAlways; add(shot)
    bar.buttons["Move to"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Papers")
    sleep(1)
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["2 papers"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts["Demo"].exists)
    XCTAssertFalse(app.staticTexts["syllabus"].exists)
    XCTAssertFalse(bar.buttons["Move to"].isEnabled)   // nothing is chosen any more
    bar.buttons["Done"].tap()

    app.staticTexts["Papers"].tap()
    XCTAssertTrue(app.staticTexts["Demo"].waitForExistence(timeout: 3))
    app.navigationBars["Papers"].buttons["Select"].tap()
    app.staticTexts["Demo"].tap()
    app.staticTexts["syllabus"].tap()
    app.navigationBars["Papers"].buttons["Remove"].tap()
    XCTAssertTrue(app.alerts["Remove 2 papers?"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format: "label ENDSWITH '(2 of 2).'")).firstMatch.exists)
    app.alerts.buttons["Remove"].tap()
    XCTAssertTrue(app.staticTexts["Empty folder"].waitForExistence(timeout: 3))
  }

  /// The bar in a window a third of the screen wide, also while papers are chosen: every button can be reached.
  func testNarrowBar() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub", "-compact"]
    app.launch()
    XCTAssertTrue(app.navigationBars.buttons["Library"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    sleep(1)
    func shot(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    shot("narrow")
    XCTAssertTrue(app.navigationBars.buttons["Open"].isHittable)
    app.navigationBars.buttons["More"].tap()
    XCTAssertTrue(app.buttons["Cheat Sheet"].waitForExistence(timeout: 3) && app.buttons["Settings"].exists)
    shot("narrow-more")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)).tap()
    app.navigationBars.buttons["Select"].tap()
    XCTAssertTrue(app.navigationBars.buttons["Done"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.navigationBars.buttons["Move to"].isHittable && app.navigationBars.buttons["Remove"].isHittable)
    shot("narrow-select")
  }

  /// Right: Pin, and Move to… with its list; on a folder Rename. Left: Remove, on a folder Remove Folder, which keeps its papers.
  func testSwipes() {
    let app = papers(["syllabus"])
    let demo = app.staticTexts["Demo"]   // XCTest calls a row with the pin's picture an image, not a cell
    demo.slide(200)
    app.buttons["Pin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForExistence(timeout: 3))
    demo.slide(200)
    app.buttons["Move to…"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Botany")
    sleep(1)
    app.alerts.buttons["Save"].tap()

    let folder = { (name: String) in app.cells.containing(.staticText, identifier: name).firstMatch }
    XCTAssertTrue(folder("Botany").waitForExistence(timeout: 3))
    folder("Botany").slide(200)
    app.buttons["Rename"].tap()
    app.alerts.textFields.firstMatch.clearAndType("Growth")
    sleep(1)
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(folder("Growth").waitForExistence(timeout: 3))

    folder("Growth").tap()   // a swipe to the right inside a folder is the row's, not the way back
    XCTAssertTrue(app.navigationBars["Growth"].waitForExistence(timeout: 3))
    demo.slide(200)
    XCTAssertTrue(app.buttons["Unpin"].waitForExistence(timeout: 3))
    app.buttons["Unpin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForNonExistence(timeout: 3))
    let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 1, dy: 0))
    edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 500, dy: 0)))   // from the window's edge it is the way back
    XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 3))

    XCTAssertTrue(folder("Growth").waitForExistence(timeout: 3))
    folder("Growth").slide(-200)
    app.buttons["Remove Folder"].tap()
    XCTAssertTrue(app.staticTexts["Growth"].waitForNonExistence(timeout: 3))
    XCTAssertTrue(demo.exists)
    demo.slide(-200)
    app.buttons["Remove"].tap()
    app.alerts.buttons["Remove"].tap()   // the app's own copy: it asks
    XCTAssertTrue(app.staticTexts["Demo"].waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["syllabus"].exists)
  }

  /// Held and drawn onto a folder, a paper goes in; with several chosen, all go. Held still, it opens its menu.
  func testDragOntoFolder() {
    let app = papers(["syllabus", "labor"])
    let row = { (name: String) in app.cells.containing(.staticText, identifier: name).firstMatch }
    let drag = { (name: String, folder: String) in
      row(name).press(forDuration: 1, thenDragTo: row(folder), withVelocity: .slow, thenHoldForDuration: 1)
    }
    row("labor").slide(200)   // not the menu: with drag on, XCTest waits a minute at each step of it
    app.buttons["Move to…"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Papers")
    sleep(1)
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["1 papers"].waitForExistence(timeout: 3))
    drag("syllabus", "Papers")
    XCTAssertTrue(app.staticTexts["2 papers"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["syllabus"].exists)

    row("Papers").tap()   // out again, then both together
    XCTAssertTrue(row("syllabus").waitForExistence(timeout: 3))
    row("syllabus").slide(200)
    app.buttons["Move to…"].tap()
    app.buttons["Out of Papers"].tap()
    app.navigationBars.buttons["Library"].tap()
    XCTAssertTrue(app.staticTexts["1 papers"].waitForExistence(timeout: 3))
    app.navigationBars.buttons["Select"].tap()
    row("Demo").tap()
    row("syllabus").tap()
    drag("syllabus", "Papers")
    XCTAssertTrue(app.staticTexts["3 papers"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Demo"].exists)
  }
}

extension XCUIElement {
  /// Slides a row sideways far enough to show its buttons, and not so far that the first one acts.
  func slide(_ dx: Double) {
    let c = coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 300, dy: 0))
    c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0)))
  }

  func clearAndType(_ text: String) {
    tap()
    let old = value as? String ?? ""
    typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
  }
}
