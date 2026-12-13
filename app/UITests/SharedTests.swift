import XCTest

/// The shared chats folder (`-shared`: a question saved there by another device).
final class SharedTests: XCTestCase {
  /// The other device's question shows, and is copied into the app's own folder: it still shows when the folder is gone.
  func testQuestionFromSharedFolder() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-shared"]
    app.launch()
    let marks = app.staticTexts["marks"]
    XCTAssertTrue(marks.waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertEqual(marks.label.split(separator: "\n").count, 1)

    app.terminate()
    app.launchArguments = []   // no `-demo`: no shared folder, the app's own copy only
    app.launch()
    app.staticTexts["Demo"].tap()
    XCTAssertTrue(marks.waitForExistence(timeout: 5))
    sleep(2)
    XCTAssertEqual(marks.label.split(separator: "\n").count, 1)
  }

  /// A paper of the other device's library shows in this one and opens from the shared folder's copy.
  func testPaperFromSharedFolder() {
    let app = XCUIApplication()
    app.launchArguments = ["-demo", "-shared"]
    app.launch()
    XCTAssertTrue(app.buttons["Box"].waitForExistence(timeout: 5))
    app.navigationBars.buttons["Library"].tap()
    XCTAssertTrue(app.staticTexts["From the iPad"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Demo"].exists)
    let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "library"; shot.lifetime = .keepAlways; add(shot)
    app.staticTexts["From the iPad"].tap()
    XCTAssertTrue(app.navigationBars["From the iPad"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["place"].waitForExistence(timeout: 5))   // the PDF is shown
  }
}
