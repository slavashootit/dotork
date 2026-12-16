// "Light from the edge": the screen edge glows on the side the finger moves; corners answer with a flash
// and unfold a fan of actions.
import Cocoa

enum Glow {
    case level(CGFloat)                         // brightness, volume: a bar that fills the edge
    case step(position: CGFloat, forward: Bool) // key presses: a short light that follows the finger
    case mode                                   // the name of the mode just switched to
    case tap                                    // a tap in the middle of the edge: only words
}

final class EdgeView: NSView {
    var side: Side = .right
    var glow: Glow = .level(0.5) { didSet { needsDisplay = true } }
    var color = Palette.cyan
    var symbol = "speaker.wave.2.fill"
    var label = ""

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        let vertical = side.isVertical
        let length = vertical ? h : w
        // `along` runs up or to the right, `inward` runs from the screen edge into the screen.
        func point(_ along: CGFloat, _ inward: CGFloat) -> CGPoint {
            switch side {
            case .left: return CGPoint(x: inward, y: along)
            case .right: return CGPoint(x: w - inward, y: along)
            case .top: return CGPoint(x: along, y: h - inward)
            case .bottom: return CGPoint(x: along, y: inward)
            }
        }
        func halo(_ along: CGFloat, _ spread: CGFloat, _ depth: CGFloat, _ tint: NSColor, _ alpha: CGFloat) {
            drawGlow(center: point(along, 0), rx: vertical ? depth : spread, ry: vertical ? spread : depth,
                     color: tint, alpha: alpha)
        }

        let from: CGFloat, to: CGFloat, textAt: CGFloat, big: String
        switch glow {
        case .level(let v):
            let lit = max(10, length * v)
            from = -8; to = lit
            textAt = min(length - 110, max(90, lit - 26))
            big = "\(Int((v * 100).rounded()))"
        case .step(let p, let forward):
            let centre = min(length - 120, max(120, length * p))
            from = centre - 70; to = centre + 70
            textAt = centre
            big = vertical ? (forward ? "↑" : "↓") : (forward ? "→" : "←")
        case .mode, .tap:
            from = length / 2 - 110; to = length / 2 + 110
            textAt = length / 2
            big = ""
        }

        let deep: CGFloat = vertical ? 225 : 165
        drawShade(center: point(textAt, 0), rx: vertical ? 290 : 210, ry: vertical ? 170 : 190, alpha: 0.8, solid: 0.42)
        halo((from + to) / 2, (to - from) / 2 + 130, deep * 0.95, color, 0.62)
        halo(to, 120, deep * 0.7, color, 0.5)      // the light is strongest where the level ends

        let a = point(from, -6), b = point(to, 5)
        let line = NSBezierPath(roundedRect: NSRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                                    width: abs(a.x - b.x), height: abs(a.y - b.y)), xRadius: 5, yRadius: 5)
        color.blended(withFraction: 0.35, of: .white)?.setFill()
        line.fill()

        let align: NSTextAlignment = side == .left ? .left : side == .right ? .right : .center
        let anchor: CGPoint
        switch side {
        case .left: anchor = CGPoint(x: 30, y: textAt)
        case .right: anchor = CGPoint(x: w - 30, y: textAt)
        case .top: anchor = CGPoint(x: textAt, y: h - 62)
        case .bottom: anchor = CGPoint(x: textAt, y: 70)
        }
        if big.isEmpty {
            drawText(label, appFont(24, .semibold, rounded: true), .white, at: CGPoint(x: anchor.x, y: side == .top ? h - 54 : anchor.y), align: align, shadow: true)
            return
        }
        drawText(big, appFont(60, .semibold, rounded: true), .white, at: CGPoint(x: anchor.x, y: anchor.y + 14),
                 align: align, shadow: true)
        // The symbol and the name share one line under the number.
        let font = appFont(14, .medium)
        let width = textSize(label, font).width + 23
        let start: CGFloat = align == .left ? anchor.x + 2 : align == .right ? anchor.x - width : anchor.x - width / 2
        let y = anchor.y - 30
        if let image = symbolImage(symbol, 13, .semibold, color) {
            image.draw(at: CGPoint(x: start + 8 - image.size.width / 2, y: y - image.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
        }
        drawText(label, font, NSColor(white: 1, alpha: 0.9), at: CGPoint(x: start + 23, y: y), shadow: true)
    }
}

final class CornerView: NSView {
    var corner: Corner = .topLeft
    var action = Assignment.none
    var label = ""
    var progress: CGFloat = 0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let left = corner == .topLeft || corner == .bottomLeft
        let top = corner == .topLeft || corner == .topRight
        let c = CGPoint(x: left ? 0 : bounds.width, y: top ? bounds.height : 0)
        let t = Motion.easeOut(progress)
        drawShade(center: c, rx: 400, ry: 250, alpha: 0.8, solid: 0.42)
        drawGlow(center: c, rx: 120 + 130 * t, ry: 120 + 130 * t, color: Palette.amber, alpha: 0.95 - 0.3 * t)
        // Two ripples, as if the corner had been touched.
        for (delay, strength) in [(CGFloat(0), CGFloat(0.7)), (0.18, 0.4)] {
            let p = Motion.easeOut(progress * 1.18 - delay)
            let r = 40 + 190 * p
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            Palette.amber.withAlphaComponent(strength * (1 - p)).setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
        guard !label.isEmpty else { return }
        let y = top ? bounds.height - 82 : 82
        let slide = 10 * (1 - t)
        let x: CGFloat = left ? 50 - slide : bounds.width - 50 + slide
        drawIcon(action, at: CGPoint(x: x, y: y), size: 19, color: .white)
        drawText(label, appFont(20, .semibold, rounded: true), .white, at: CGPoint(x: left ? x + 26 : x - 26, y: y),
                 align: left ? .left : .right, shadow: true)
    }
}

/// The fan: several actions on an arc around a corner; the finger's direction picks one.
final class FanView: NSView {
    var art = FanArt(corner: .topRight, items: [], radius: 330, node: 23, fontSize: 16) { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        art.draw(cornerAt: CGPoint(x: art.left ? 0 : bounds.width, y: art.top ? bounds.height : 0))
    }
}

private func lightPanel(_ view: NSView) -> NSPanel {
    let p = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
    p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.ignoresMouseEvents = true
    p.hidesOnDeactivate = false
    p.sharingType = CommandLine.arguments.contains("--demo") ? .readOnly : .none
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    p.contentView = view
    p.alphaValue = 0
    return p
}

private final class Fader {
    let panel: NSPanel
    private var hide: DispatchWorkItem?
    private var generation = 0
    init(_ view: NSView) { panel = lightPanel(view) }

    /// Stays up until `close()`.
    func open() {
        generation += 1
        hide?.cancel()
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.1; panel.animator().alphaValue = 1 }
    }

    func close(_ duration: Double = 0.18) {
        let current = generation
        NSAnimationContext.runAnimationGroup({ $0.duration = duration; panel.animator().alphaValue = 0 },
            completionHandler: { if current == self.generation { self.panel.orderOut(nil) } })
    }

    func show(for seconds: Double) {
        open()
        let work = DispatchWorkItem { [weak self] in self?.close(0.4) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

final class Light {
    private let edgeView = EdgeView(frame: NSRect(x: 0, y: 0, width: 260, height: 800))
    private let cornerView = CornerView(frame: NSRect(x: 0, y: 0, width: 420, height: 300))
    private let fanView = FanView(frame: NSRect(x: 0, y: 0, width: 620, height: 460))
    private lazy var edge = Fader(edgeView)
    private lazy var corner = Fader(cornerView)
    private lazy var fan = Fader(fanView)
    private let cornerTicker = Ticker(), fanTicker = Ticker()

    private var pointerScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    private var builtInScreen: NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == Brightness.builtIn
        } ?? pointerScreen
    }

    private func place(_ panel: NSPanel, at c: Corner) {
        guard let f = pointerScreen?.frame, let size = panel.contentView?.frame.size else { return }
        let left = c == .topLeft || c == .bottomLeft, top = c == .topLeft || c == .topRight
        panel.setFrame(NSRect(x: left ? f.minX : f.maxX - size.width, y: top ? f.maxY - size.height : f.minY,
                              width: size.width, height: size.height), display: false)
    }

    func openFan(_ c: Corner, _ items: [Assignment]) {
        place(fan.panel, at: c)
        fanView.art.corner = c
        fanView.art.items = items
        fanView.art.pick = nil
        fan.open()
        fanTicker.run(0.42) { [weak self] p in self?.fanView.art.progress = p }
    }

    func pickFan(_ i: Int?) { fanView.art.pick = i }
    func closeFan() { fan.close() }

    private func show(_ side: Side, on screen: NSScreen?, _ glow: Glow, _ color: NSColor, _ symbol: String,
                      _ label: String, for seconds: Double) {
        guard let f = screen?.frame else { return }
        let thick: CGFloat = side.isVertical ? 290 : 190
        let frame: NSRect
        switch side {
        case .left: frame = NSRect(x: f.minX, y: f.minY, width: thick, height: f.height)
        case .right: frame = NSRect(x: f.maxX - thick, y: f.minY, width: thick, height: f.height)
        case .top: frame = NSRect(x: f.minX, y: f.maxY - thick, width: f.width, height: thick)
        case .bottom: frame = NSRect(x: f.minX, y: f.minY, width: f.width, height: thick)
        }
        edge.panel.setFrame(frame, display: false)
        edgeView.side = side
        edgeView.label = label
        edgeView.symbol = symbol
        edgeView.color = color
        edgeView.glow = glow
        edge.show(for: seconds)
    }

    /// Brightness changes the built-in screen only, so its light belongs there.
    func showLevel(_ value: Float, side: Side, of action: Assignment) {
        show(side, on: action.id == "brightness" ? builtInScreen : pointerScreen, .level(CGFloat(value)),
             Palette.color(for: action), action.symbol, action.title, for: 0.9)
    }

    func showStep(position: Float, side: Side, forward: Bool, of action: Assignment) {
        show(side, on: pointerScreen, .step(position: CGFloat(position), forward: forward),
             Palette.mint, action.symbol, action.title, for: 0.8)
    }

    /// A tap in the middle of an edge answers like a corner: amber light and words.
    func showTap(_ side: Side, label: String) {
        show(side, on: pointerScreen, .tap, Palette.amber, "", label, for: 0.85)
    }

    func showMode(_ name: String) { show(.top, on: pointerScreen, .mode, .white, "", name, for: 1.1) }

    func flash(_ c: Corner, _ action: Assignment, label: String) {
        place(corner.panel, at: c)
        cornerView.corner = c
        cornerView.action = action
        cornerView.label = label
        cornerTicker.run(0.7) { [weak self] p in self?.cornerView.progress = p }
        corner.show(for: 0.85)
    }
}
