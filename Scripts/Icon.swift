import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let side = size * factor
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = graphics
    let g = graphics.cgContext
    g.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
    let shape = NSBezierPath(
      roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 188, yRadius: 188)
    g.saveGState()
    g.setShadow(
      offset: CGSize(width: 0, height: -14), blur: 30, color: CGColor(gray: 0, alpha: 0.26))
    NSColor.systemTeal.setFill()
    shape.fill()
    g.restoreGState()
    NSGradient(
      starting: NSColor(srgbRed: 0.10, green: 0.64, blue: 0.48, alpha: 1),
      ending: NSColor(srgbRed: 0.015, green: 0.28, blue: 0.24, alpha: 1))!.draw(
        in: shape, angle: -70)
    g.setLineWidth(34)
    g.setLineCap(.round)
    g.setStrokeColor(CGColor(gray: 1, alpha: 1))
    g.move(to: .init(x: 512, y: 249))
    g.addLine(to: .init(x: 512, y: 640))
    g.strokePath()
    for side in [1.0, -1.0] {
      g.saveGState()
      g.translateBy(x: 512, y: 0)
      g.scaleBy(x: side, y: 1)
      for (y, w) in [(305.0, 260.0), (491.0, 216.0)] {
        g.move(to: .init(x: 0, y: y))
        g.addCurve(
          to: .init(x: w, y: y + 195), control1: .init(x: w * 0.87, y: y + 16),
          control2: .init(x: w, y: y + 20))
        g.addCurve(
          to: .init(x: 0, y: y + 4), control1: .init(x: w * 0.23, y: y + 160),
          control2: .init(x: 40, y: y + 125))
        g.setFillColor(CGColor(gray: 1, alpha: side == 1 ? 1 : 0.82))
        g.fillPath()
      }
      g.restoreGState()
    }
    g.move(to: .init(x: 512, y: 592))
    g.addCurve(
      to: .init(x: 512, y: 821), control1: .init(x: 400, y: 689), control2: .init(x: 482, y: 790))
    g.addCurve(
      to: .init(x: 512, y: 592), control1: .init(x: 542, y: 790), control2: .init(x: 624, y: 689))
    g.setFillColor(CGColor(red: 0.87, green: 1, blue: 0.68, alpha: 1))
    g.fillPath()
    let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent(name))
  }
}
