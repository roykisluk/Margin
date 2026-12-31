import XCTest
@testable import MarginCore

final class AnnotationsTests: XCTestCase {
  let pdf = "abc-3"
  func h(_ id: String, at t: TimeInterval = 0, color: String = "yellow") -> Highlight {
    Highlight(id: id, page: 0, color: color, rects: [MarkRect(x: 0.1, y: 0.1, w: 0.5, h: 0.02)],
              createdAt: Date(timeIntervalSince1970: 1_000), updatedAt: Date(timeIntervalSince1970: 1_000 + t))
  }
  func ink(_ d: [UInt8], at t: TimeInterval) -> PageInk {
    PageInk(page: 0, data: Data(d), updatedAt: Date(timeIntervalSince1970: 1_000 + t))
  }

  func testHighlightRoundTrip() throws {
    let s = AnnotationStore(local: tempDir(), shared: nil)
    try s.save(h("x"), pdf)
    XCTAssertEqual(s.load(pdf).highlights, [h("x")])
  }

  /// A strikethrough is a file of its own kind, on both devices and as a tombstone, so an older version never rewrites one.
  func testStrikeHasItsOwnFile() throws {
    let local = tempDir(), shared = tempDir(), other = tempDir()
    let a = AnnotationStore(local: local, shared: shared), b = AnnotationStore(local: other, shared: shared)
    var s = h("x"); s.strike = true
    try a.save(s, pdf)
    XCTAssertEqual(b.load(pdf).highlights, [s])
    try a.delete(s, pdf)
    XCTAssertEqual(b.load(pdf).highlights, [])
    for f in [local, shared, other] {
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.appendingPathComponent("Annotations/\(pdf)").path), ["s-x.json"])
    }
  }

  func testLastChangeWins() throws {
    let shared = tempDir(), local = tempDir()
    let a = AnnotationStore(local: local, shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    try a.save(h("x"), pdf)
    try b.save(h("x", at: 5, color: "green"), pdf)
    XCTAssertEqual(a.load(pdf).highlights.first?.color, "green")
    XCTAssertEqual(AnnotationStore(local: local, shared: nil).load(pdf).highlights.first?.color, "green")
  }

  func testDeleteIsKept() throws {
    let shared = tempDir()
    let a = AnnotationStore(local: tempDir(), shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    try a.save(h("x"), pdf)
    XCTAssertEqual(b.load(pdf).highlights.count, 1)
    try a.delete(h("x"), pdf)
    XCTAssertEqual(a.load(pdf).highlights, [])
    XCTAssertEqual(b.load(pdf).highlights, [])   // b's older local copy does not bring it back
  }

  func testInkLaterWinsAndEmptyClears() throws {
    let shared = tempDir()
    let a = AnnotationStore(local: tempDir(), shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    try a.saveInk(ink([1, 2], at: 0), pdf)
    XCTAssertEqual(b.load(pdf).ink[0]?.data, Data([1, 2]))
    try b.saveInk(ink([], at: 5), pdf)
    XCTAssertEqual(a.load(pdf).ink[0]?.data, Data())
    XCTAssertEqual(b.load(pdf).ink[0]?.data, Data())
  }

  func t(_ id: String, _ text: String, at t: TimeInterval = 0) -> TextBox {
    TextBox(id: id, page: 2, x: 0.25, y: 0.5, text: text, color: "pink", createdAt: Date(timeIntervalSince1970: 1_000),
            updatedAt: Date(timeIntervalSince1970: 1_000 + t))
  }

  func testTextRoundTrip() throws {
    let s = AnnotationStore(local: tempDir(), shared: nil)
    try s.save(t("x", "why \"this\"?\nשכר"), pdf)
    XCTAssertEqual(s.load(pdf).texts, [t("x", "why \"this\"?\nשכר")])
    XCTAssertEqual(s.load(pdf).highlights, [])
  }

  func testTextSharedChangedAndDeleted() throws {
    let shared = tempDir()
    let a = AnnotationStore(local: tempDir(), shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    try a.save(t("x", "one"), pdf)
    XCTAssertEqual(b.load(pdf).texts.map(\.text), ["one"])
    try b.save(t("x", "two", at: 5), pdf)
    XCTAssertEqual(a.load(pdf).texts.map(\.text), ["two"])
    try a.delete(t("x", "two", at: 5), pdf)
    XCTAssertEqual(b.load(pdf).texts, [])   // b's own older copy does not bring it back
  }

  /// What an older Margin relies on: a text has a file of its own kind, which it skips, and the other files stay as they were.
  func testTextLeavesTheOtherFilesAlone() throws {
    let local = tempDir(), dir = local.appendingPathComponent("Annotations/\(pdf)")
    let s = AnnotationStore(local: local, shared: nil)
    try s.save(h("x"), pdf)
    try s.saveInk(ink([1, 2], at: 0), pdf)
    let before = try ["h-x.json", "ink-0.json"].map { try Data(contentsOf: dir.appendingPathComponent($0)) }
    try s.save(t("y", "note"), pdf)
    _ = s.load(pdf)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), ["h-x.json", "ink-0.json", "t-y.json"])
    XCTAssertEqual(try ["h-x.json", "ink-0.json"].map { try Data(contentsOf: dir.appendingPathComponent($0)) }, before)
  }

  func testRightToLeft() {
    XCTAssertEqual(["שכר w", "(1) שכר", "wage שכר", "12", "", "أجر"].map(isRightToLeft), [true, true, false, false, false, true])
  }

  func testDamagedFileSkipped() throws {
    let local = tempDir()
    let s = AnnotationStore(local: local, shared: nil)
    try s.save(h("x"), pdf)
    let bad = local.appendingPathComponent("Annotations/\(pdf)/h-bad.json")
    try Data("nope".utf8).write(to: bad)
    XCTAssertEqual(s.load(pdf).highlights.map(\.id), ["x"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
  }

  func testDoesNotDisturbQuestions() throws {
    let local = tempDir()
    try AnnotationStore(local: local, shared: nil).save(h("x"), pdf)
    XCTAssertEqual(ChatStore(local: local, shared: nil).load(pdf), [])
  }

  /// A bookmark reaches the other device, and so does its removal.
  func testBookmarks() throws {
    let shared = tempDir(), a = AnnotationStore(local: tempDir(), shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    let m = Bookmark(id: "x", page: 4, createdAt: Date(timeIntervalSince1970: 1_000))
    try a.save(m, pdf)
    XCTAssertEqual(b.load(pdf).bookmarks, [m])
    try b.delete(m, pdf)
    XCTAssertEqual(a.load(pdf).bookmarks, [])
  }

  /// What is still in iCloud is not read (that would wait for the download) and not written over: it may be the later one.
  func testWhatIsStillInICloudIsLeftAlone() throws {
    let shared = tempDir(), mac = AnnotationStore(local: tempDir(), shared: shared), pad = AnnotationStore(local: tempDir(), shared: shared)
    try mac.save(h("x"), pdf); try mac.saveInk(ink([1], at: 0), pdf)
    try pad.save(h("x", at: 5, color: "green"), pdf); try pad.saveInk(ink([2], at: 5), pdf)
    for folder in [false, true] {   // the files, then the whole folder
      mac.chats.inCloud = { $0.path.contains(shared.lastPathComponent) && ($0.pathExtension == "json") != folder }
      XCTAssertEqual(mac.load(pdf).highlights.first?.color, "yellow")
      XCTAssertEqual(mac.load(pdf).ink[0]?.data, Data([1]))
      XCTAssertTrue(mac.chats.isWaiting(pdf))
    }
    mac.chats.inCloud = { _ in false }
    XCTAssertFalse(mac.chats.isWaiting(pdf))
    XCTAssertEqual(mac.load(pdf).highlights.first?.color, "green")
    XCTAssertEqual(mac.load(pdf).ink[0]?.data, Data([2]))
  }
}
