import XCTest
import CoreGraphics
@testable import MarginCore

final class ChatStoreTests: XCTestCase {
  let pdf = "abc-3"
  func q(_ id: String, at t: TimeInterval = 0, answer: String = "a") -> Question {
    Question(id: id, page: 0, rect: MarkRect(x: 0.1, y: 0.1, w: 0.2, h: 0.05), text: "rho",
             turns: [Turn(id: "u1", role: "user", content: "why?"), Turn(id: "a1", role: "assistant", content: answer, parent: "u1")],
             createdAt: Date(timeIntervalSince1970: 1_000 + t), updatedAt: Date(timeIntervalSince1970: 1_000 + t))
  }

  func testRoundTrip() throws {
    let s = ChatStore(local: tempDir(), shared: nil)
    try s.save(q("x"), pdf)
    XCTAssertEqual(s.load(pdf), [q("x")])
  }

  func testTwoDevices() throws {
    let shared = tempDir()
    let a = ChatStore(local: tempDir(), shared: shared), b = ChatStore(local: tempDir(), shared: shared)
    try a.save(q("x"), pdf); try b.save(q("y", at: 1), pdf)
    XCTAssertEqual(a.load(pdf).map(\.id), ["x", "y"])
    XCTAssertEqual(b.load(pdf).map(\.id), ["x", "y"])
  }

  func testNewerWins() throws {
    let shared = tempDir()
    let a = ChatStore(local: tempDir(), shared: shared), b = ChatStore(local: tempDir(), shared: shared)
    try a.save(q("x"), pdf)
    var later = q("x", answer: "better"); later.updatedAt = Date(timeIntervalSince1970: 5_000)
    try b.save(later, pdf)
    XCTAssertEqual(a.load(pdf).first?.turns.last?.content, "better")
  }

  func testDeleteStaysDeleted() throws {
    let shared = tempDir()
    let a = ChatStore(local: tempDir(), shared: shared), b = ChatStore(local: tempDir(), shared: shared)
    try a.save(q("x"), pdf)
    XCTAssertEqual(b.load(pdf).count, 1)          // B now has it locally too
    try a.delete(q("x"), pdf)
    XCTAssertEqual(b.load(pdf).count, 0)
    XCTAssertEqual(a.load(pdf).count, 0)
    XCTAssertEqual(b.load(pdf).count, 0)          // and B's local copy did not bring it back
  }

  func testSharedMissing() throws {
    let shared = tempDir().appendingPathComponent("later")
    let s = ChatStore(local: tempDir(), shared: shared)
    XCTAssertNoThrow(try s.save(q("x"), pdf))
    try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
    XCTAssertEqual(s.load(pdf).count, 1)
    XCTAssertTrue(FileManager.default.fileExists(atPath: shared.appendingPathComponent("\(pdf)/x.json").path))
  }

  func testDamagedFile() throws {
    let local = tempDir()
    let s = ChatStore(local: local, shared: nil)
    try s.save(q("x"), pdf)
    let bad = local.appendingPathComponent("\(pdf)/bad.json")
    try Data("{\"id\": \"bad\", \"pa".utf8).write(to: bad)
    XCTAssertEqual(s.load(pdf).map(\.id), ["x"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
  }

  func testPdfID() throws {
    let data = pdfWithSquare(size: CGSize(width: 100, height: 100), red: CGRect(x: 10, y: 10, width: 10, height: 10))
    let dir = tempDir()
    let one = dir.appendingPathComponent("one.pdf"), two = dir.appendingPathComponent("two.pdf")
    try data.write(to: one); try data.write(to: two)
    let id1 = pdfID(CGPDFDocument(one as CFURL)!, data: try Data(contentsOf: one))
    let id2 = pdfID(CGPDFDocument(two as CFURL)!, data: try Data(contentsOf: two))
    XCTAssertEqual(id1, id2)
    XCTAssertTrue(id1.hasSuffix("-1"))

    // A hand-made PDF with no /ID in its trailer: the ID is the SHA-256 of the bytes.
    let bare = minimalPDF()
    let doc = CGPDFDocument(CGDataProvider(data: bare as CFData)!)!
    XCTAssertNil(doc.fileIdentifier)
    XCTAssertEqual(pdfID(doc, data: bare).count, 64 + 2)
  }

  func minimalPDF() -> Data {
    var s = "%PDF-1.4\n", offsets: [Int] = []
    for o in ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
              "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"] {
      offsets.append(s.utf8.count); s += "\(offsets.count) 0 obj\n\(o)\nendobj\n"
    }
    let xref = s.utf8.count
    s += "xref\n0 4\n0000000000 65535 f \n" + offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
    s += "trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
    return Data(s.utf8)
  }

  func testQuestionStillInICloudIsLeftAlone() throws {
    let shared = tempDir(), mac = ChatStore(local: tempDir(), shared: shared), pad = ChatStore(local: tempDir(), shared: shared)
    var q = Question(page: 0, rect: .page, text: "old")
    try mac.save(q, "p-1")
    q.text = "new"; q.updatedAt = q.updatedAt.addingTimeInterval(5)
    try pad.save(q, "p-1")
    mac.inCloud = { $0.path.contains(shared.lastPathComponent) && $0.pathExtension == "json" }
    XCTAssertEqual(mac.load("p-1").map(\.text), ["old"])
    XCTAssertTrue(mac.isWaiting("p-1"))
    mac.inCloud = { _ in false }
    XCTAssertEqual(mac.load("p-1").map(\.text), ["new"])
  }
}
