import AppKit
// Margin's icon (run: swift tools/icon.swift app/Margin/Assets.xcassets/AppIcon.appiconset/icon.png): a page of text on ink blue, one passage boxed, its numbered mark in the margin.
let S = 1024.0
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)   // top-left origin
func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a) }
// background: ink blue, lighter at the top
let grad = CGGradient(colorsSpace: nil, colors: [c(42, 72, 112), c(22, 40, 68)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: S), options: [])
// the page, with a soft shadow
let page = CGRect(x: 222, y: 150, width: 580, height: 740)
ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: c(0, 0, 0, 0.35))
ctx.setFillColor(c(250, 247, 240)); ctx.addPath(CGPath(roundedRect: page, cornerWidth: 34, cornerHeight: 34, transform: nil)); ctx.fillPath()
ctx.restoreGState()
// lines of text
let lens = [400, 430, 360, 350, 300, 410, 380, 250]
ctx.setFillColor(c(170, 176, 186))
for (i, l) in lens.enumerated() {
  let r = CGRect(x: 290, y: 238 + Double(i) * 76, width: Double(l), height: 26)
  ctx.addPath(CGPath(roundedRect: r, cornerWidth: 13, cornerHeight: 13, transform: nil)); ctx.fillPath()
}
// the boxed passage
let amber = c(242, 160, 40)
let box = CGRect(x: 268, y: 446, width: 400, height: 146)
ctx.setFillColor(c(242, 160, 40, 0.16)); ctx.fill(box)
ctx.setStrokeColor(amber); ctx.setLineWidth(14); ctx.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil)); ctx.strokePath()
// its mark in the margin
ctx.setFillColor(amber); ctx.fillEllipse(in: CGRect(x: 702, y: 482, width: 74, height: 74))
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
