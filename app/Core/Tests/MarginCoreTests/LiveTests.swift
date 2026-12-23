import XCTest
@testable import MarginCore

final class LiveTests: XCTestCase {
  var root = URL(fileURLWithPath: "/")
  var folder: LiveFolder { LiveFolder(root.appendingPathComponent("doc-1")) }

  override func setUp() { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  func mark(_ id: String, _ note: String = "move this", at: Date = Date(timeIntervalSince1970: 1_800_000_000.123)) -> LiveMark {
    LiveMark(id: id, page: 3, label: "2", click: 1, shape: .arrow, strokes: [[LivePoint(x: 0.1, y: 0.2), LivePoint(x: 0.8, y: 0.7)]],
             words: "arrow", under: "wage", pageText: "wage = 1", messages: [LiveMessage(id: "m-" + id, text: note, at: at)])
  }

  func mode(_ u: URL) throws -> Int { try XCTUnwrap(FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions] as? Int) }

  func testRoundTrip() throws {
    let m = mark("x", "מהיר \n it's \"quoted\"")
    try folder.save(m, picture: Data("a".utf8), marked: Data("b".utf8))
    XCTAssertEqual(folder.marks(), [m])
    XCTAssertEqual(try mode(root.appendingPathComponent("doc-1")), 0o700)
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("doc-1/marks/x.png")), Data("a".utf8))
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("doc-1/marks/x-marked.png")), Data("b".utf8))
  }

  /// A second message is saved without new pictures: the first ones stay.
  func testPicturesStay() throws {
    var m = mark("x")
    try folder.save(m, picture: Data("a".utf8), marked: Data("b".utf8))
    m.messages.append(LiveMessage(id: "m2", text: "and this", at: Date(timeIntervalSince1970: 1_800_000_001)))
    try folder.save(m, picture: nil, marked: nil)
    XCTAssertEqual(folder.marks(), [m])
    XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("doc-1/marks/x.png")), Data("a".utf8))
  }

  func testDamagedFileIsSkipped() throws {
    try folder.save(mark("good"), picture: nil, marked: nil)
    let bad = root.appendingPathComponent("doc-1/marks/x.json")
    try Data("{\"id\":".utf8).write(to: bad)
    XCTAssertEqual(folder.marks().map(\.id), ["good"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
  }

  /// The mark is what the plugin looks for, so it is written last: with a picture missing there is no mark.
  func testPicturesComeFirst() throws {
    let marks = root.appendingPathComponent("doc-1/marks"), fm = FileManager.default
    try fm.createDirectory(at: marks.appendingPathComponent("x-marked.png/full"), withIntermediateDirectories: true)
    XCTAssertThrowsError(try folder.save(mark("x"), picture: Data("a".utf8), marked: Data("b".utf8)))
    XCTAssertEqual(folder.marks(), [])
    try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: marks.path)
    XCTAssertThrowsError(try folder.save(mark("y"), picture: Data("a".utf8), marked: Data("b".utf8)))
    XCTAssertEqual(folder.marks(), [])
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: marks.path)
  }

  /// What the plugin writes: JavaScript's dates have milliseconds, others have none.
  func testPluginsFiles() throws {
    try folder.save(mark("x"), picture: nil, marked: nil)
    let dir = root.appendingPathComponent("doc-1")
    XCTAssertNil(folder.info())
    XCTAssertEqual(LiveFolder.all(in: root).count, 0)
    for beat in ["2026-12-23T10:00:00.250Z", "2026-12-23T10:00:00Z"] {
      try Data(#"{"main":"/a/main.typ","root":"/a","session":"s","beat":"\#(beat)"}"#.utf8).write(to: dir.appendingPathComponent("live.json"))
      XCTAssertEqual(try XCTUnwrap(folder.info()).beat.timeIntervalSince1970, 1_798_020_000, accuracy: 0.3)
    }
    XCTAssertEqual(LiveFolder.all(in: root).map(\.id), ["doc-1"])
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("replies"), withIntermediateDirectories: true)
    try Data(#"{"state":"answer","turns":[{"to":"m-x","text":"Yes."}]}"#.utf8).write(to: dir.appendingPathComponent("replies/x.json"))
    try Data("{".utf8).write(to: dir.appendingPathComponent("replies/y.json"))
    XCTAssertEqual(folder.replies(), ["x": LiveReply(state: "answer", turns: [.init(to: "m-x", text: "Yes.")])])
  }

  func testWords() {
    func p(_ x: Double, _ y: Double) -> LivePoint { LivePoint(x: x, y: y) }
    XCTAssertEqual(liveWords(.arrow, [[p(0.1, 0.2), p(0.8, 0.7)]]), "arrow from 10%, 20% to 80%, 70% (from the left, from the top)")
    XCTAssertEqual(liveWords(.arrow, [[p(0.8, 0.7), p(0.1, 0.2)]]), "arrow from 80%, 70% to 10%, 20% (from the left, from the top)")
    XCTAssertEqual(liveWords(.box, [[p(0.1, 0.2), p(0.5, 0.4)]]), "box from 10%, 20% to 50%, 40% (from the left, from the top)")
    XCTAssertEqual(liveWords(.box, [[p(0.5, 0.4), p(0.1, 0.2)]]), "box from 10%, 20% to 50%, 40% (from the left, from the top)")
    XCTAssertEqual(liveWords(.draw, [[p(0.1, 0.2), p(0.3, 0.1)], [p(0.5, 0.4)]]),
                   "drawing from 10%, 10% to 50%, 40% (from the left, from the top)")
  }

  func testKeys() {
    XCTAssertEqual(["a", "l", "d", "c", "b", "B", "x"].map { liveShape(typed: $0, key: 0) }, [.arrow, .line, .draw, .circle, .box, .box, nil])
    // Hebrew: what the same keys type, with the keys' numbers (A is 4)
    XCTAssertEqual([("ש", 4), ("ך", 15), ("ג", 7), ("ב", 6), ("נ", 5), ("ס", 27)].map { liveShape(typed: $0.0, key: $0.1) },
                   [.arrow, .line, .draw, .circle, .box, nil])
    XCTAssertNil(liveShape(typed: "q", key: 4))   // a French keyboard: the letter counts, not the place
    XCTAssertNil(liveShape(typed: "", key: 80))   // an arrow key
  }

  func testState() {
    var m = mark("x")
    let last = m.messages[0].id
    XCTAssertEqual(liveState(m, nil), "waiting")
    XCTAssertEqual(liveState(m, LiveReply(state: "working", turns: [])), "working")
    XCTAssertEqual(liveState(m, LiveReply(state: "done", turns: [.init(to: last, text: "Moved.")])), "done")
    m.messages.append(LiveMessage(id: "m2", text: "why?", at: Date()))   // a new message is not answered by the old answer
    XCTAssertEqual(liveState(m, LiveReply(state: "done", turns: [.init(to: last, text: "Moved.")])), "waiting")
    XCTAssertEqual(liveState(m, LiveReply(state: "working", turns: [.init(to: last, text: "Moved.")])), "working")
  }

  func testPageMap() {
    func pages(_ s: String...) -> [(label: String, text: String)] {
      s.map { let p = $0.split(separator: " ", maxSplits: 1).map(String.init); return (p[0], p[1]) }
    }
    XCTAssertEqual(livePageMap(pages("1 a", "2 b", "2 bc", "3 d"), pages("1 a", "2 new", "2 b", "2 bc", "3 d")), [0, 2, 3, 4])
    // a slide put in and its neighbour changed
    XCTAssertEqual(livePageMap(pages("1 a", "2 b", "3 c"), pages("1 a", "2 x", "3 B", "4 c")), [0, 2, 3])
    // nothing in common: the label and the click settle it
    XCTAssertEqual(livePageMap(pages("1 a", "3 b", "9 c"), pages("1 a", "2 x", "3 y", "9 c")), [0, 2, 3])
    XCTAssertEqual(livePageMap(pages("1 a", "2 b", "3 c"), pages("1 a", "2 c")), [0, 0, 1])   // removed
    XCTAssertEqual(livePageMap(pages("1 a"), []), [0])
    for (old, new) in [(["a", "b", "c"], ["a", "b1", "b2", "c"]), (["a", "b", "c"], ["a", "c"]), (["a", "b"], ["new", "a", "b"]),
                       (["a", "b c", "d"], ["a", "x", "b c e", "d"])] {
      XCTAssertEqual(livePageMap(old.map { ("", $0) }, new.map { ("", $0) }), pageMap(old, new))
    }
  }

  /// Margin's own note of the build its marks are placed on, for one that changed while the deck was closed.
  func testShownPages() throws {
    XCTAssertNil(folder.shownPages())
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    try folder.saveShown([("1", "a"), ("2", "ב \"b\"")])
    let p = try XCTUnwrap(folder.shownPages())
    XCTAssertEqual(p.map(\.label), ["1", "2"])
    XCTAssertEqual(p.map(\.text), ["a", "ב \"b\""])
  }

  /// Slide numbers in a footer change every later page when a slide is put in: that must not take seconds.
  func testPageMapOfALongDeck() {
    func deck(_ skip: Int?) -> [(label: String, text: String)] {
      (0..<160).map { n in
        let k = skip.map { n < $0 ? n : n == $0 ? 999 : n - 1 } ?? n
        return ("\(n + 1)", (0..<80).map { "w\(k * 37 + $0 * 11)" }.joined(separator: " ") + " \(n + 1) / 160")
      }
    }
    let start = Date()
    XCTAssertEqual(livePageMap(deck(nil), deck(20)), (0..<160).map { $0 < 20 ? $0 : min($0 + 1, 159) })
    XCTAssertLessThan(Date().timeIntervalSince(start), 1)
  }
}
