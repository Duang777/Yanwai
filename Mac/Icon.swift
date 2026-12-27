import AppKit

// Monochrome input menu glyph, with separate 1x and 2x representations.
let image = NSImage(size: NSSize(width: 18, height: 18))
for scale in [1, 2] {
  let side = 18 * scale
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else { fatalError("Cannot create icon") }
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  let label = NSAttributedString(
    string: "言",
    attributes: [
      .font: NSFont.systemFont(ofSize: CGFloat(15 * scale), weight: .bold),
      .foregroundColor: NSColor.black,
    ])
  let size = label.size()
  label.draw(at: NSPoint(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2))
  NSGraphicsContext.restoreGraphicsState()
  bitmap.size = image.size
  image.addRepresentation(bitmap)
}
guard let data = image.tiffRepresentation else { fatalError("Missing TIFF data") }
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
