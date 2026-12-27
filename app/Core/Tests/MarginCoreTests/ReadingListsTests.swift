import XCTest
@testable import MarginCore

final class ReadingListsTests: XCTestCase {
  func testFirstPage() {
    XCTAssertEqual(firstPage("14-22"), 13)   // from 0
    XCTAssertEqual(firstPage("pp. 3, 7–9"), 2)
    XCTAssertEqual(firstPage("12"), 11)
    XCTAssertNil(firstPage(""))
    XCTAssertNil(firstPage("the introduction"))
    XCTAssertNil(firstPage("0"))
    XCTAssertNil(firstPage("99999999999999999999999"))
  }

  func testKeepsOrderPagesAndNotes() throws {
    let dir = tempDir()
    var l = ReadingList(name: "Networks", purpose: "Section 3")
    l.items = [ReadingItem(paper: "p1", title: "A", pages: "1-12", note: "setup only"), ReadingItem(title: "Book, ch. 4")]
    try ReadingLists(local: dir, shared: nil).save(l)
    let got = try XCTUnwrap(ReadingLists(local: dir, shared: nil).load().first)
    XCTAssertEqual(got.name, "Networks")
    XCTAssertEqual(got.purpose, "Section 3")
    XCTAssertEqual(got.items, l.items)
  }

  func testListsAreByName() throws {
    let s = ReadingLists(local: tempDir(), shared: nil)
    for n in ["Week 10", "week 2", "Banking"] { try s.save(ReadingList(name: n)) }
    XCTAssertEqual(s.load().map(\.name), ["Banking", "week 2", "Week 10"])
  }

  func testUpdateReadsTheOtherDevicesChangeFirst() throws {
    let shared = tempDir()
    let mac = ReadingLists(local: tempDir(), shared: shared), pad = ReadingLists(local: tempDir(), shared: shared)
    let l = ReadingList(name: "Networks", updatedAt: Date(timeIntervalSinceNow: -60))
    try mac.save(l)
    try pad.update(l.id) { $0.items.append(ReadingItem(title: "A")) }
    try mac.update(l.id) { $0.items.append(ReadingItem(title: "B")) }
    XCTAssertEqual(pad.load().first?.items.map(\.title), ["A", "B"])
  }

  func testDeletedStaysDeletedOnBoth() throws {
    let shared = tempDir()
    let mac = ReadingLists(local: tempDir(), shared: shared), pad = ReadingLists(local: tempDir(), shared: shared)
    let l = ReadingList(name: "Networks", updatedAt: Date(timeIntervalSinceNow: -60))
    try mac.save(l)
    XCTAssertEqual(pad.load().count, 1)
    try mac.delete(l.id)
    XCTAssertEqual(pad.load(), [])
    XCTAssertEqual(mac.load(), [])
    XCTAssertThrowsError(try pad.update(l.id) { $0.items.append(ReadingItem(title: "A")) })
  }

  func testListsMadeBeforeAFolderIsPickedReachIt() throws {
    let local = tempDir(), shared = tempDir()
    try ReadingLists(local: local, shared: nil).save(ReadingList(name: "Networks"))
    _ = ReadingLists(local: local, shared: shared).load()
    XCTAssertEqual(ReadingLists(local: tempDir(), shared: shared).load().map(\.name), ["Networks"])
  }

  func testDamagedFileIsSkippedAndAFolderThatIsGoneIsNotMade() throws {
    let local = tempDir(), gone = tempDir().appendingPathComponent("gone")
    let s = ReadingLists(local: local, shared: gone)
    try s.save(ReadingList(name: "Networks"))
    try Data("{".utf8).write(to: local.appendingPathComponent("ReadingLists/bad.json"))
    XCTAssertEqual(s.load().map(\.name), ["Networks"])
    XCTAssertFalse(FileManager.default.fileExists(atPath: gone.path))
  }
}
