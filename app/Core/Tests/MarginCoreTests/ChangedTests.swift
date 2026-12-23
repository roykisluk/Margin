import XCTest
import PDFKit
@testable import MarginCore

final class ChangedTests: XCTestCase {
  func image(_ w: Int, _ h: Int, _ squares: CGRect...) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.setFillColor(CGColor(red: 0, green: 0, blue: 0.5, alpha: 1))
    for s in squares { c.fill(CGRect(x: s.minX, y: CGFloat(h) - s.maxY, width: s.width, height: s.height)) }   // from the top left
    return c.makeImage()!
  }

  func testNothingChanged() {
    let a = image(800, 450, CGRect(x: 40, y: 40, width: 80, height: 80))
    XCTAssertEqual(changedRects(a, image(800, 450, CGRect(x: 40, y: 40, width: 80, height: 80))), [])
  }

  func testMovedSquare() {
    let rects = changedRects(image(800, 450, CGRect(x: 40, y: 40, width: 80, height: 80)),
                             image(800, 450, CGRect(x: 640, y: 330, width: 80, height: 80)))
    XCTAssertEqual(rects.count, 2)
    for (x, y) in [(40.0, 40.0), (640.0, 330.0)] {
      let hit = rects.first { $0.x <= x / 800 && $0.y <= y / 450 && $0.x + $0.w >= (x + 80) / 800 && $0.y + $0.h >= (y + 80) / 450 }
      XCTAssertNotNil(hit)
      XCTAssertLessThan(hit!.w, 0.2)   // round the square, not half the page
      XCTAssertLessThan(hit!.h, 0.3)
    }
  }

  func testOtherSize() { XCTAssertEqual(changedRects(image(800, 450), image(800, 600)), []) }

  /// A turned page is drawn as it is shown.
  func testPageImage() throws {
    let data = pdfWithSquare(size: CGSize(width: 200, height: 100), red: CGRect(x: 0, y: 0, width: 20, height: 20))   // bottom left
    let page = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
    let blank = try XCTUnwrap(PDFDocument(data: pdfWithSquare(size: CGSize(width: 200, height: 100), red: .zero))?.page(at: 0))
    let r = changedRects(try XCTUnwrap(pageImage(blank)), try XCTUnwrap(pageImage(page)))
    XCTAssertEqual(r.count, 1)
    XCTAssertEqual(r[0].x, 0, accuracy: 0.01)
    XCTAssertEqual(r[0].y + r[0].h, 1, accuracy: 0.01)
    page.rotation = 90; blank.rotation = 90   // the bottom left corner is now the top left
    let t = changedRects(try XCTUnwrap(pageImage(blank)), try XCTUnwrap(pageImage(page)))
    XCTAssertEqual(t.count, 1)
    XCTAssertEqual(t[0].x, 0, accuracy: 0.01)
    XCTAssertEqual(t[0].y, 0, accuracy: 0.01)
  }
}
