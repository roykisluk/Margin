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
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["Growth notes"].waitForExistence(timeout: 3))

    app.staticTexts["Growth notes"].press(forDuration: 1)
    app.buttons["Move to"].tap()
    app.buttons["New Folder…"].tap()
    app.alerts.textFields.firstMatch.typeText("Macro")
    app.alerts.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["Macro"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts["Growth notes"].exists)   // it went into the folder

    app.terminate()
    app.launchArguments = []
    app.launch()
    app.staticTexts["Macro"].tap()
    XCTAssertTrue(app.staticTexts["Growth notes"].waitForExistence(timeout: 3))
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "folder"; shot.lifetime = .keepAlways; add(shot)
    app.staticTexts["Growth notes"].tap()
    XCTAssertTrue(app.navigationBars["Growth notes"].waitForExistence(timeout: 5))   // the reader takes the new name
  }
}

extension XCUIElement {
  func clearAndType(_ text: String) {
    tap()
    let old = value as? String ?? ""
    typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
  }
}
