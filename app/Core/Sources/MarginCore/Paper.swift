import Foundation
import CoreGraphics
import PDFKit
import ImageIO
import UniformTypeIdentifiers

/// The paper's text, one string per page.
public struct Paper {
  public let title: String
  public let pages: [String]
  public init(title: String, pages: [String]) { self.title = title; self.pages = pages }

  /// Reads every page's text. Slow on a long book: give it its own PDFDocument, off the main thread.
  public init(title: String, document: PDFDocument) {
    self.init(title: title, pages: (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" })
  }

  func marked(_ i: Int) -> String { "\n--- page \(i + 1) ---\n" + pages[i] }

  /// The whole paper if it fits in `limit`. Otherwise the fixed block of whole pages that holds `page` (from 0),
  /// so questions on nearby pages send the same text and reuse the cache.
  public func text(around page: Int, limit: Int = 150_000) -> String {
    let parts = pages.indices.map { String(marked($0).prefix(limit)) }   // one page over the limit is cut
    if parts.reduce(0, { $0 + $1.count }) <= limit { return parts.joined() }
    var start = 0, size = 0
    for i in parts.indices {
      if size + parts[i].count > limit {          // page i opens a new block
        if page < i { return block(parts, start, i - 1) }
        start = i; size = 0
      }
      size += parts[i].count
    }
    return block(parts, start, parts.count - 1)
  }

  func block(_ parts: [String], _ a: Int, _ b: Int) -> String {
    "[Pages \(a + 1) to \(b + 1) of \(pages.count); the rest of the paper is left out for length.]"
      + parts[a...b].joined()
  }
}

/// A PNG of the marked area, drawn from the page itself: padded by 0.012 of the page on each side and scaled by the
/// box's width, so small equations come out sharp. Rotation and the crop box are respected.
public func crop(_ page: PDFPage, _ rect: MarkRect) -> Data {
  let box = page.bounds(for: .cropBox)
  let turned = page.rotation % 180 != 0
  let W = Double(turned ? box.height : box.width), H = Double(turned ? box.width : box.height)
  let pad = 0.012
  let x = max(0, rect.x - pad), y = max(0, rect.y - pad)
  let w = min(1 - x, rect.w + 2 * pad), h = min(1 - y, rect.h + 2 * pad)
  var sc = min(5, max(2.5, 1500 / max(1, w * W)))
  while (w * W * sc) * (h * H * sc) > 2.6e7 { sc *= 0.85 }
  let pw = max(1, Int((w * W * sc).rounded())), ph = max(1, Int((h * H * sc).rounded()))
  let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
  ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
  ctx.scaleBy(x: sc, y: sc)
  ctx.translateBy(x: -x * W, y: -(1 - y - h) * H)   // PDF space counts from the bottom left
  page.draw(with: .cropBox, to: ctx)                 // draws the page as shown, at (0, 0, W, H)
  let out = NSMutableData()
  let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
  CGImageDestinationFinalize(dest)
  return out as Data
}
