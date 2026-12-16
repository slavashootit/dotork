// Shared drawing: the palette, soft light, text and symbols.
import Cocoa

enum Palette {
    static let amber = NSColor(srgbRed: 1.0, green: 0.71, blue: 0.34, alpha: 1)
    static let cyan = NSColor(srgbRed: 0.50, green: 0.87, blue: 1.0, alpha: 1)
    static let mint = NSColor(srgbRed: 0.56, green: 0.94, blue: 0.72, alpha: 1)
    static let ink = NSColor(srgbRed: 0.043, green: 0.055, blue: 0.075, alpha: 1)
    static let window = NSColor(srgbRed: 0.055, green: 0.067, blue: 0.086, alpha: 1)

    static func color(for a: Assignment) -> NSColor {
        switch a.id {
        case "brightness": return amber
        case "volume": return cyan
        case "step": return mint
        default: return .white
        }
    }
}

enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Settles at 1 with a small overshoot.
    static func spring(_ t: CGFloat) -> CGFloat {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        return 1 - exp(-6.5 * t) * cos(7.2 * t) * (1 - t * 0.15)
    }

    static func easeOut(_ t: CGFloat) -> CGFloat { 1 - pow(1 - min(1, max(0, t)), 3) }
}

/// Runs a 0…1 animation; `step` is called on every frame.
final class Ticker {
    private var timer: Timer?

    func run(_ duration: Double, _ step: @escaping (CGFloat) -> Void) {
        timer?.invalidate()
        if Motion.reduced { step(1); return }
        step(0)
        let start = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { t in
            let p = min(1, (ProcessInfo.processInfo.systemUptime - start) / duration)
            step(CGFloat(p))
            if p >= 1 { t.invalidate() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }
}

/// Light with a Gaussian falloff: many stops, so no visible ring where a straight gradient would bend.
func drawGlow(center: CGPoint, rx: CGFloat, ry: CGFloat, color: NSColor, alpha: CGFloat) {
    guard alpha > 0.003, rx > 0, ry > 0, let ctx = NSGraphicsContext.current?.cgContext else { return }
    let stops = (0...14).map { CGFloat($0) / 14 }
    let colors = stops.map { t in color.withAlphaComponent(alpha * (exp(-4.2 * t * t) - exp(-4.2)) / (1 - exp(-4.2))).cgColor }
    guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                                    locations: stops) else { return }
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.scaleBy(x: rx, y: ry)
    ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

/// A dark backing that stays even under the text and then melts away, so white letters read on a white window.
func drawShade(center: CGPoint, rx: CGFloat, ry: CGFloat, alpha: CGFloat, solid: CGFloat = 0.5) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    let stops = (0...16).map { CGFloat($0) / 16 }
    let colors = stops.map { t -> CGColor in
        let k = min(1, max(0, (1 - t) / (1 - solid)))
        return Palette.ink.withAlphaComponent(alpha * k * k * (3 - 2 * k)).cgColor
    }
    guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops) else { return }
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.scaleBy(x: rx, y: ry)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

func appFont(_ size: CGFloat, _ weight: NSFont.Weight, rounded: Bool = false) -> NSFont {
    let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    guard rounded, let d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded) else { return font }
    return NSFont(descriptor: d, size: size) ?? font
}

func textSize(_ text: String, _ font: NSFont) -> NSSize { (text as NSString).size(withAttributes: [.font: font]) }

/// `at.y` is the vertical middle of the line.
func drawText(_ text: String, _ font: NSFont, _ color: NSColor, at: CGPoint, align: NSTextAlignment = .left,
              shadow: Bool = false, maxWidth: CGFloat = .greatestFiniteMagnitude) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    style.alignment = align
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
    if shadow {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.7)
        s.shadowBlurRadius = 8
        attributes[.shadow] = s
    }
    let size = textSize(text, font)
    let w = min(ceil(size.width) + 1, maxWidth)
    var x = at.x
    if align == .right { x -= w }
    if align == .center { x -= w / 2 }
    (text as NSString).draw(in: NSRect(x: x, y: at.y - size.height / 2, width: w, height: size.height),
                            withAttributes: attributes)
}

func symbolImage(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
}

/// An app action shows the app's own icon, the rest show a symbol.
func drawIcon(_ a: Assignment, at c: CGPoint, size: CGFloat, color: NSColor, alpha: CGFloat = 1) {
    if a.id == "app", let path = a.path, FileManager.default.fileExists(atPath: path) {
        let s = size * 1.75
        NSWorkspace.shared.icon(forFile: path)
            .draw(in: NSRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s), from: .zero,
                  operation: .sourceOver, fraction: alpha)
        return
    }
    guard let image = symbolImage(a.symbol, size, .semibold, color) else { return }
    image.draw(in: NSRect(x: c.x - image.size.width / 2, y: c.y - image.size.height / 2,
                          width: image.size.width, height: image.size.height),
               from: .zero, operation: .sourceOver, fraction: alpha)
}

/// The fan is drawn the same way on the screen and in the settings window; only the scale differs.
struct FanArt {
    var corner: Corner
    var items: [Assignment]
    var pick: Int?
    var progress: CGFloat = 1   // 0…1, unfolding
    var radius: CGFloat         // of the arc the items sit on
    var node: CGFloat           // half the height of an item
    var fontSize: CGFloat
    var dense: CGFloat = 0.72   // darkness of the shade in the corner

    var left: Bool { corner == .topLeft || corner == .bottomLeft }
    var top: Bool { corner == .topLeft || corner == .topRight }

    /// Centre of an item's icon, measured from the corner: x across, y along the side.
    func centre(_ i: Int) -> CGPoint {
        let y = node * 1.95 + CGFloat(i) * (node * 2 + node * 0.42)
        return CGPoint(x: max(node * 2, (max(0, radius * radius - y * y)).squareRoot()), y: y)
    }

    func draw(cornerAt o: CGPoint) {
        func place(_ p: CGPoint) -> CGPoint { CGPoint(x: left ? o.x + p.x : o.x - p.x, y: top ? o.y - p.y : o.y + p.y) }
        let open = Motion.easeOut(progress)
        let reach = radius * 1.3 * (0.7 + 0.3 * open)
        drawShade(center: o, rx: reach, ry: reach, alpha: dense * open, solid: 0.35)
        drawGlow(center: o, rx: radius * 0.7, ry: radius * 0.7, color: Palette.amber, alpha: 0.8 * open)

        for (i, item) in items.enumerated() {
            let t = Motion.spring(progress * 1.5 - CGFloat(i) * 0.08)
            guard t > 0 else { continue }
            let full = centre(i), chosen = i == pick, fade = min(1, t)
            let c = place(CGPoint(x: full.x * t, y: full.y * t))
            let font = appFont(fontSize, .semibold)
            let length = textSize(item.title, font).width + node * 2.75
            let grow: CGFloat = chosen ? node * 0.1 : 0
            // One capsule holds the icon and the name: readable over any window.
            let box = NSRect(x: left ? c.x - node : c.x + node - length, y: c.y - node, width: length, height: node * 2)
                .insetBy(dx: -grow, dy: -grow)
            if chosen { drawGlow(center: CGPoint(x: box.midX, y: box.midY), rx: box.width * 0.8, ry: node * 2.6, color: Palette.amber, alpha: 0.6) }
            let capsule = NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
            (chosen ? Palette.amber : Palette.ink.blended(withFraction: 0.09, of: .white)!.withAlphaComponent(0.93 * fade)).setFill()
            capsule.fill()
            if !chosen {
                NSColor(white: 1, alpha: 0.14 * fade).setStroke()
                capsule.lineWidth = 1
                capsule.stroke()
            }
            drawIcon(item, at: CGPoint(x: left ? c.x + node * 0.08 : c.x - node * 0.08, y: c.y), size: node * 0.72,
                     color: chosen ? Palette.ink : .white, alpha: fade)
            drawText(item.title, font, chosen ? Palette.ink : NSColor(white: 1, alpha: 0.94 * fade),
                     at: CGPoint(x: left ? c.x + node * 1.1 : c.x - node * 1.1, y: c.y), align: left ? .left : .right)
        }
    }
}
