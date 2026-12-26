import AppKit

let context = CGContext(
  data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red: 0.16, green: 0.37, blue: 0.96, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
context.setStrokeColor(CGColor(gray: 1, alpha: 1))
context.setLineWidth(82)
context.setLineCap(.round)
for (index, height) in [160, 420, 290, 530, 190].enumerated() {
  let x = 232 + index * 140
  context.move(to: CGPoint(x: x, y: 512 - height / 2))
  context.addLine(to: CGPoint(x: x, y: 512 + height / 2))
  context.strokePath()
}
let image = NSBitmapImageRep(cgImage: context.makeImage()!)
try image.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"))
