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
}

extension XCUIElement {
  func clearAndType(_ text: String) {
    tap()
    let old = value as? String ?? ""
    typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
  }
}
