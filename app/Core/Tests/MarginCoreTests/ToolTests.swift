import XCTest
import CoreGraphics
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

  func testLettersPick() {
    func got(_ keys: [String], live: Bool) -> [Pick?] { keys.map { pick(typed: $0, key: 0, live: live) } }
    XCTAssertEqual(got(["b", "h", "s", "d", "a", "l", "c", "t", "v", "e", "k", "D", "x"], live: false),
                   [.tool(.ask), .tool(.highlight), .tool(.strike), .tool(.pen), .shape(.arrow), .shape(.line), .shape(.circle), .tool(.text), .tool(.dictate), .tool(.eraser),
                    .tool(.laser), .tool(.pen), nil])
    XCTAssertEqual(got(["a", "l", "d", "c", "b", "t", "h", "s", "e", "k", "B", "x"], live: true),
                   [.shape(.arrow), .shape(.line), .shape(.draw), .shape(.circle), .shape(.box), .tool(.text), .tool(.highlight), .tool(.strike), .tool(.eraser),
                    .tool(.laser), .shape(.box), nil])
    for live in [true, false] { XCTAssertEqual(Set(picks(live: live).map(\.key)).count, live ? 10 : 11) }   // no letter twice
  }

  /// Hebrew: what the same keys type, with the keys' numbers (A is 4).
  func testKeysPlaceCountsInHebrew() {
    XCTAssertEqual([("ש", 4), ("ך", 15), ("ג", 7), ("ב", 6), ("נ", 5), ("ל", 14), ("א", 23), ("ס", 27)].map { pick(typed: $0.0, key: $0.1, live: true) },
                   [.shape(.arrow), .shape(.line), .shape(.draw), .shape(.circle), .shape(.box), .tool(.laser), .tool(.text), nil])
    XCTAssertNil(pick(typed: "q", key: 4, live: false))   // a French keyboard: the letter counts, not the place
    XCTAssertNil(pick(typed: "", key: 80, live: false))   // an arrow key
  }

  func testDictationKeyIsFreeOnALiveDeckAndWorksInHebrew() {
    XCTAssertNil(picks(live: true).first { $0.key == dictationKey })
    XCTAssertEqual(pick(typed: "ה", key: 25, live: false), .tool(.dictate))
    XCTAssertEqual(letter(typed: "V", key: 25), dictationKey)
    XCTAssertEqual(letter(typed: "ה", key: 25), dictationKey)
    XCTAssertNil(letter(typed: "", key: 41))
  }

  func testPhrasesJoin() {
    XCTAssertEqual(dictated("Why is this", after: nil), "Why is this")
    XCTAssertEqual(dictated("Why", after: "a"), " Why")
    XCTAssertEqual(dictated("Why", after: " "), "Why")
    XCTAssertEqual(dictated("Why", after: "\n"), "Why")
    XCTAssertEqual(dictated(". The next one", after: "a"), ". The next one")
    XCTAssertEqual(dictated("one\ntwo\n", after: "a"), " one two")
    XCTAssertEqual(dictated("", after: "a"), "")
  }

  func testPenPath() {
    let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 110, y: 20)
    let line = penPath(.line, from: a, to: b, head: 14)
    XCTAssertEqual([line.first, line.last], [a, b])
    let arrow = penPath(.arrow, from: a, to: b, head: 14)
    XCTAssertEqual(arrow.first, a)
    XCTAssertEqual(arrow.filter { $0 == b }.count, 6)   // the tip, reached and come back to
    let sides = arrow.filter { $0 != a && $0 != b }
    XCTAssertTrue(sides.allSatisfy { $0.x < b.x && abs(hypot($0.x - b.x, $0.y - b.y) - 14) < 0.001 })
    XCTAssertTrue(sides.contains { $0.y < 20 } && sides.contains { $0.y > 20 })
    let circle = penPath(.circle, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 40, y: 20), head: 14)
    XCTAssertEqual([circle.map(\.x).min()!, circle.map(\.x).max()!, circle.map(\.y).min()!, circle.map(\.y).max()!], [0, 40, 0, 20])
  }
}
