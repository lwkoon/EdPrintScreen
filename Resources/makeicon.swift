// Usage: makeicon <output.iconset>
import AppKit
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (pt, k) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = pt * k
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let t = NSAffineTransform(); t.scale(by: s); t.concat()
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.75, alpha: 1),
               ending: NSColor(srgbRed: 0.10, green: 0.25, blue: 0.55, alpha: 1))!.draw(in: body, angle: -90)
    NSColor.white.setStroke()
    let p = NSBezierPath(); p.lineWidth = 48; p.lineCapStyle = .round; p.lineJoinStyle = .round
    let lo: CGFloat = 290, hi: CGFloat = 734, l: CGFloat = 130
    for (x, y, dx, dy) in [(lo, lo, l, l), (hi, lo, -l, l), (lo, hi, l, -l), (hi, hi, -l, -l)] {
        p.move(to: NSPoint(x: x + dx, y: y)); p.line(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x, y: y + dy))
    }
    p.stroke()
    NSColor(srgbRed: 1, green: 0.78, blue: 0.2, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 412, y: 412, width: 200, height: 200)).fill()
    try! rep.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(dir)/icon_\(pt)x\(pt)\(k == 2 ? "@2x" : "").png"))
}
