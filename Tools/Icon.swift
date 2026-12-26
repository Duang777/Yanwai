import AppKit

let context = CGContext(
  data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
context.setFillColor(CGColor(red: 0.85, green: 0.44, blue: 0.31, alpha: 1))
context.fillEllipse(in: CGRect(x: 211, y: 211, width: 602, height: 602))
context.setStrokeColor(CGColor(gray: 0.06, alpha: 1))
context.setLineWidth(58)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 124, y: 512))
for (x, y) in [(245, 512), (337, 650), (452, 354), (572, 698), (689, 425), (755, 512), (900, 512)] {
  context.addLine(to: CGPoint(x: x, y: y))
}
context.strokePath()
let image = NSBitmapImageRep(cgImage: context.makeImage()!)
try image.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"))
