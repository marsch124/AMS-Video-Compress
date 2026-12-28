import AppKit
// App icon: calm violet, one white hand-drawn symbol: a film picture pressed from both sides. swift Tools/make-icon.swift
func symbol(_ c: CGContext) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 7.7, y: 7.1)); p.addCurve(to: CGPoint(x: 16.3, y: 7.1), control1: CGPoint(x: 10.6, y: 6.7), control2: CGPoint(x: 13.4, y: 6.8))
    p.addQuadCurve(to: CGPoint(x: 17.2, y: 8.1), control: CGPoint(x: 17.1, y: 7.2)); p.addQuadCurve(to: CGPoint(x: 17.15, y: 15.9), control: CGPoint(x: 17.45, y: 12))
    p.addQuadCurve(to: CGPoint(x: 16.3, y: 16.85), control: CGPoint(x: 17.1, y: 16.75)); p.addQuadCurve(to: CGPoint(x: 7.7, y: 16.85), control: CGPoint(x: 12, y: 17.2))
    p.addQuadCurve(to: CGPoint(x: 6.85, y: 15.9), control: CGPoint(x: 6.9, y: 16.75)); p.addQuadCurve(to: CGPoint(x: 6.8, y: 8.1), control: CGPoint(x: 6.6, y: 12)); p.addQuadCurve(to: CGPoint(x: 7.7, y: 7.1), control: CGPoint(x: 6.9, y: 7.2)); p.closeSubpath()
    p.move(to: CGPoint(x: 10.7, y: 10)); p.addLine(to: CGPoint(x: 10.75, y: 14)); p.addLine(to: CGPoint(x: 14, y: 12.05)); p.closeSubpath()
    for (x, d) in [(4.5, -1.0), (19.5, 1.0)] as [(CGFloat, CGFloat)] { p.move(to: CGPoint(x: x + 2.9 * d, y: 12)); p.addLine(to: CGPoint(x: x, y: 12)); p.move(to: CGPoint(x: x + 1.5 * d, y: 10.5)); p.addLine(to: CGPoint(x: x, y: 12)); p.addLine(to: CGPoint(x: x + 1.5 * d, y: 13.5)) }
    c.addPath(p); c.setLineWidth(1.35); c.strokePath()
}
func draw(_ size: Int, _ tile: CGFloat, _ round: Bool) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: (round ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    let side = CGFloat(size) * tile, inset = (CGFloat(size) - side) / 2, r = CGRect(x: inset, y: inset, width: side, height: side)
    c.saveGState(); if round { c.addPath(CGPath(roundedRect: r, cornerWidth: side * 0.2237, cornerHeight: side * 0.2237, transform: nil)); c.clip() }
    let g = CGGradient(colorsSpace: cs, colors: [CGColor(red: 0.43, green: 0.32, blue: 0.86, alpha: 1), CGColor(red: 0.30, green: 0.19, blue: 0.70, alpha: 1)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: []); c.restoreGState()
    let s = side * 0.98 / 24, off = inset + (side - 24 * s) / 2
    c.translateBy(x: off, y: CGFloat(size) - off); c.scaleBy(x: s, y: -s); c.setStrokeColor(.white); c.setLineCap(.round); c.setLineJoin(.round); symbol(c)
    return c.makeImage()!
}
let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/App/Resources/Assets.xcassets/AppIcon.appiconset")
func put(_ i: CGImage, _ n: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(n)) }
put(draw(1024, 1, false), "icon-1024.png")
for (n, p) in [("mac-16", 16), ("mac-16@2x", 32), ("mac-32", 32), ("mac-32@2x", 64), ("mac-128", 128), ("mac-128@2x", 256), ("mac-256", 256), ("mac-256@2x", 512), ("mac-512", 512), ("mac-512@2x", 1024)] { put(draw(p, 0.805, true), n + ".png") }
