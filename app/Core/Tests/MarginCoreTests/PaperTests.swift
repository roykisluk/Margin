import XCTest
import PDFKit
@testable import MarginCore

final class PaperTests: XCTestCase {
  func testShortPaperWhole() {
    let p = Paper(title: "t", pages: ["one", "two"])
    let t = p.text(around: 1)
    XCTAssertTrue(t.contains("--- page 1 ---\none") && t.contains("--- page 2 ---\ntwo"))
    XCTAssertFalse(t.hasPrefix("[Pages"))
  }

  func testLongPaperKeepsAskedPage() {
    let p = Paper(title: "t", pages: (0..<600).map { _ in String(repeating: "x", count: 1_000) })
    let t = p.text(around: 450)
    XCTAssertTrue(t.contains("--- page 451 ---"))      // page 450 from 0 is the 451st
    let first = t.split(separator: "\n", maxSplits: 1)[0]
    XCTAssertTrue(first.hasPrefix("[Pages"))
    XCTAssertLessThanOrEqual(t.count - first.count, 150_000 + 1)
    XCTAssertEqual(t, p.text(around: 451))
    XCTAssertNotEqual(t, p.text(around: 0))
  }

  func testCropRotated() {
    // 200 x 100 page, red square at x 20-40, y 60-80 (from the bottom left): on the unturned page it is at
    // x 0.1-0.2, y 0.2-0.4 from the top left. Turned 90 degrees clockwise, it shows at x 0.6-0.8, y 0.1-0.2.
    let doc = PDFDocument(data: pdfWithSquare(size: CGSize(width: 200, height: 100), red: CGRect(x: 20, y: 60, width: 20, height: 20)))!
    let page = doc.page(at: 0)!
    XCTAssertTrue(isRed(centre(crop(page, MarkRect(x: 0.1, y: 0.2, w: 0.1, h: 0.2)))))
    page.rotation = 90
    XCTAssertTrue(isRed(centre(crop(page, MarkRect(x: 0.6, y: 0.1, w: 0.2, h: 0.1)))))
    XCTAssertFalse(isRed(centre(crop(page, MarkRect(x: 0.1, y: 0.2, w: 0.1, h: 0.2)))))
  }

  func testCropBox() {
    let doc = PDFDocument(data: pdfWithSquare(size: CGSize(width: 200, height: 100), red: CGRect(x: 20, y: 60, width: 20, height: 20)))!
    let page = doc.page(at: 0)!
    page.setBounds(CGRect(x: 10, y: 0, width: 100, height: 100), for: .cropBox)
    // in the crop box: x (20-10)/100 = 0.1 to 0.3, y from the top 0.2 to 0.4
    XCTAssertTrue(isRed(centre(crop(page, MarkRect(x: 0.1, y: 0.2, w: 0.2, h: 0.2)))))
  }

  /// With room to write beside the page (30% of its width on both sides), a box still gives its own part of the page.
  func testCropWithRoom() {
    for (turn, box, wide) in [(0, MarkRect(x: 0.1, y: 0.2, w: 0.1, h: 0.2), CGRect(x: -60, y: 0, width: 320, height: 100)),
                              (90, MarkRect(x: 0.6, y: 0.1, w: 0.2, h: 0.1), CGRect(x: 0, y: -30, width: 200, height: 160))] {
      let doc = PDFDocument(data: pdfWithSquare(size: CGSize(width: 200, height: 100), red: CGRect(x: 20, y: 60, width: 20, height: 20)))!
      let page = doc.page(at: 0)!
      page.rotation = turn
      page.setBounds(wide, for: .mediaBox)
      page.setBounds(wide, for: .cropBox)
      XCTAssertTrue(isRed(centre(crop(page, box.shown(room: 0.3)))), "turned \(turn)")
      XCTAssertFalse(isRed(centre(crop(page, box))), "turned \(turn)")
    }
  }
}
