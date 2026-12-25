import XCTest

/// The library the app starts on: rename, a new folder, both kept across launches; Name sorting.
final class LibraryTests: XCTestCase {
  func testRenameAndFolderSurviveRelaunch() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo"]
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
    app.launchArguments = ["-demo"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    app.staticTexts["Demo"].press(forDuration: 1)
    app.buttons["Pin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForExistence(timeout: 3))

    app.terminate()
    app.launchArguments = ["-library"]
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

  /// The library with two papers in it: "Demo", and "syllabus", a document of the stub relay's.
  func twoPapers() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-stub"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    app.navigationBars.buttons["Edit a Document"].tap()
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'syllabus, '")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    XCTAssertTrue(app.navigationBars.buttons["Send Marks"].waitForExistence(timeout: 10))
    app.navigationBars.buttons["Library"].tap()
    XCTAssertTrue(app.staticTexts["syllabus"].waitForExistence(timeout: 5))
    return app
  }

  /// Two chosen papers go into a new folder together; there, two are removed after one question.
  func testSelectSeveralMoveAndRemove() {
    let app = twoPapers(), bar = app.navigationBars.firstMatch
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

  /// Right: Pin, and Move to… with its list; on a folder Rename. Left: Remove, on a folder Remove Folder, which keeps its papers.
  func testSwipes() {
    let app = twoPapers()
    let demo = app.cells.containing(.staticText, identifier: "Demo").firstMatch
    demo.slide(200)
    app.buttons["Pin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForExistence(timeout: 3))
    demo.slide(200)
    app.buttons["Move to…"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Botany")
    app.alerts.buttons["Save"].tap()

    let folder = { (name: String) in app.cells.containing(.staticText, identifier: name).firstMatch }
    XCTAssertTrue(folder("Botany").waitForExistence(timeout: 3))
    folder("Botany").slide(200)
    app.buttons["Rename"].tap()
    app.alerts.textFields.firstMatch.clearAndType("Growth")
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(folder("Growth").waitForExistence(timeout: 3))

    folder("Growth").tap()   // a swipe to the right inside a folder is the row's, not the way back
    XCTAssertTrue(app.navigationBars["Growth"].waitForExistence(timeout: 3))
    demo.slide(200)
    XCTAssertTrue(app.buttons["Unpin"].waitForExistence(timeout: 3))
    app.buttons["Unpin"].tap()
    XCTAssertTrue(app.images["Pinned"].waitForNonExistence(timeout: 3))
    app.navigationBars.buttons["Library"].tap()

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
}

extension XCUIElement {
  /// Slides a row sideways far enough to show its buttons, and not so far that the first one acts.
  func slide(_ dx: Double) {
    let c = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0)))
  }

  func clearAndType(_ text: String) {
    tap()
    let old = value as? String ?? ""
    typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
  }
}
