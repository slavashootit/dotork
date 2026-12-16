// Draws the app icon: a dark trackpad whose edges are lit to different levels, with a fingertip on the right one.
// Usage: swift make_icon.swift <out.iconset>
import Cocoa

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let amber = NSColor(srgbRed: 1, green: 0.71, blue: 0.34, alpha: 1)
let cyan = NSColor(srgbRed: 0.50, green: 0.87, blue: 1, alpha: 1)

func glow(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ color: NSColor, _ alpha: CGFloat) {
    let ctx = NSGraphicsContext.current!.cgContext
    let stops = (0...16).map { CGFloat($0) / 16 }
    let colors = stops.map { t in color.withAlphaComponent(alpha * (exp(-4.2 * t * t) - exp(-4.2)) / (1 - exp(-4.2))).cgColor }
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops)!
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.scaleBy(x: rx, y: ry)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(starting: NSColor(srgbRed: 0.17, green: 0.195, blue: 0.235, alpha: 1),
               ending: NSColor(srgbRed: 0.055, green: 0.067, blue: 0.09, alpha: 1))!.draw(in: body, angle: -90)
    // Two levels: the light climbs the edge and is strongest where it ends.
    let leftTop: CGFloat = 470, rightTop: CGFloat = 640
    glow(CGPoint(x: 100, y: 285), 400, 420, amber, 0.62)
    glow(CGPoint(x: 100, y: leftTop), 300, 260, amber, 0.5)
    glow(CGPoint(x: 924, y: 370), 420, 500, cyan, 0.62)
    glow(CGPoint(x: 924, y: rightTop), 330, 290, cyan, 0.6)
    let small = px <= 32
    let bar: CGFloat = small ? 92 : 58
    amber.setFill()
    NSBezierPath(roundedRect: NSRect(x: 100 - bar, y: 0, width: bar * 2, height: leftTop), xRadius: bar, yRadius: bar).fill()
    cyan.setFill()
    NSBezierPath(roundedRect: NSRect(x: 924 - bar, y: 0, width: bar * 2, height: rightTop), xRadius: bar, yRadius: bar).fill()
    // The fingertip.
    let r: CGFloat = small ? 132 : 104
    let tip = CGPoint(x: small ? 730 : 762, y: rightTop - 20)
    glow(tip, r * 2.6, r * 2.6, .white, 0.55)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)).fill()
    NSGraphicsContext.restoreGraphicsState()
    if !small {
        NSColor(white: 1, alpha: 0.16).setStroke()
        let rim = NSBezierPath(roundedRect: body.insetBy(dx: 3, dy: 3), xRadius: 183, yRadius: 183)
        rim.lineWidth = 6
        rim.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try! draw(size * scale).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
