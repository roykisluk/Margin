import Foundation
import CoreGraphics
import ImageIO
import PDFKit

func tempDir() -> URL {
  let u = FileManager.default.temporaryDirectory.appendingPathComponent("margin-" + UUID().uuidString)
  try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
  return u
}

/// A one-page PDF, `size` points, with a red square at `red` (PDF coordinates, from the bottom left).
func pdfWithSquare(size: CGSize, red: CGRect) -> Data {
  let out = NSMutableData()
  var box = CGRect(origin: .zero, size: size)
  let ctx = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: &box, nil)!
  ctx.beginPDFPage(nil)
  ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
  ctx.fill(red)
  ctx.endPDFPage()
  ctx.closePDF()
  return out as Data
}

/// The colour at the centre of a PNG, as (r, g, b) from 0 to 255.
func centre(_ png: Data) -> (Int, Int, Int) {
  let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil)!
  var px = [UInt8](repeating: 0, count: 4)
  let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
  return (Int(px[0]), Int(px[1]), Int(px[2]))
}

func isRed(_ c: (Int, Int, Int)) -> Bool { c.0 > 200 && c.1 < 60 && c.2 < 60 }
