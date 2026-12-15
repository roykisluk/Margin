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
}
