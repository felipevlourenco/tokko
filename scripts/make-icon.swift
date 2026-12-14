// Renders resources/AppIcon.icns: the landing-page "dots" mark (light green) on a dark green rounded square (macOS icon grid).
// Run: swift scripts/make-icon.swift   (re-run only when changing the design; the .icns is committed)
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 100 / 1024
    let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: tile, xRadius: s * 185 / 1024, yRadius: s * 185 / 1024)
    NSGradient(colors: [NSColor(red: 0.086, green: 0.165, blue: 0.090, alpha: 1), NSColor(red: 0.059, green: 0.122, blue: 0.063, alpha: 1)])!
        .draw(in: path, angle: -60)
    // Mark geometry is the landing page's 24x24 "dots" SVG, scaled to ~52% of the canvas and centred.
    let u = s * 0.52 / 20, o = (s - 20 * u) / 2 - 2 * u   // artwork spans 2...22 in both axes
    func p(_ v: CGFloat) -> CGFloat { o + v * u }
    NSColor(red: 0.776, green: 0.945, blue: 0.616, alpha: 1).setFill()   // #c6f19d
    for (cx, cy) in [(6.5, 6.5), (17.5, 6.5), (6.5, 17.5)] as [(CGFloat, CGFloat)] {
        NSBezierPath(ovalIn: NSRect(x: p(cx - 4.5), y: p(24 - cy - 4.5), width: 9 * u, height: 9 * u)).fill()
    }
    NSBezierPath(roundedRect: NSRect(x: p(13), y: p(24 - 22), width: 9 * u, height: 9 * u), xRadius: 1.5 * u, yRadius: 1.5 * u).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = "build/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: dir)
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: URL(fileURLWithPath: "\(dir)/icon_\(base)x\(base).png"))
    try render(base * 2).write(to: URL(fileURLWithPath: "\(dir)/icon_\(base)x\(base)@2x.png"))
}
