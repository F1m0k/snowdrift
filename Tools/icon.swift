import Cocoa
let out = CommandLine.arguments[1]
for (name, px) in [("16",16),("16@2x",32),("32",32),("32@2x",64),("128",128),("128@2x",256),("256",256),("256@2x",512),("512",512),("512@2x",1024)] {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let s = CGFloat(px), inset = s * 0.09
  let r = NSRect(x: inset, y: inset, width: s - 2*inset, height: s - 2*inset)
  let path = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
  NSGradient(colors: [NSColor(red: 0.10, green: 0.16, blue: 0.36, alpha: 1), NSColor(red: 0.30, green: 0.52, blue: 0.85, alpha: 1)])!.draw(in: path, angle: 90)
  // сугроб снизу
  NSGraphicsContext.current?.saveGraphicsState(); path.addClip()
  let drift = NSBezierPath()
  drift.move(to: NSPoint(x: r.minX, y: r.minY))
  drift.line(to: NSPoint(x: r.minX, y: r.minY + r.height * 0.2))
  drift.curve(to: NSPoint(x: r.maxX, y: r.minY + r.height * 0.16), controlPoint1: NSPoint(x: r.midX - r.width*0.2, y: r.minY + r.height*0.34), controlPoint2: NSPoint(x: r.midX + r.width*0.2, y: r.minY + r.height*0.08))
  drift.line(to: NSPoint(x: r.maxX, y: r.minY)); drift.close()
  NSColor.white.setFill(); drift.fill()
  NSGraphicsContext.current?.restoreGraphicsState()
  let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .medium)
  if let img = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
    let tinted = NSImage(size: img.size, flipped: false) { rr in img.draw(in: rr); NSColor.white.set(); rr.fill(using: .sourceAtop); return true }
    let sz = tinted.size
    tinted.draw(in: NSRect(x: (s - sz.width)/2, y: (s - sz.height)/2 + s*0.06, width: sz.width, height: sz.height))
  }
  NSGraphicsContext.restoreGraphicsState()
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
