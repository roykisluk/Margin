import XCTest
@testable import MarginCore

final class ToolTests: XCTestCase {
  func testBackSwapsLastTwo() {
    var h = ToolHistory()
    h.pick(.highlight); h.pick(.pen)
    h.back(); XCTAssertEqual(h.current, .highlight)
    h.back(); XCTAssertEqual(h.current, .pen)
  }

  func testBackWithNoHistoryStays() {
    var h = ToolHistory()
    h.back()
    XCTAssertEqual(h.current, .ask)
  }

  /// Picking the tool already in use keeps the one before it, so a double tap still goes back there.
  func testRepeatPickKeepsPrevious() {
    var h = ToolHistory()
    h.pick(.pen); h.pick(.pen)
    h.back(); XCTAssertEqual(h.current, .ask)
  }
}
