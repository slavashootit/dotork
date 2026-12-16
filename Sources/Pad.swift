// The live picture of the trackpad in the settings window.
import Cocoa

enum Zone: Hashable {
    case corner(Corner), edge(Side)
    static let all: [Zone] = [.corner(.topLeft), .edge(.top), .corner(.topRight), .edge(.left), .edge(.right),
                              .corner(.bottomLeft), .edge(.bottom), .corner(.bottomRight)]

    var title: String {
        switch self {
        case .corner(.topLeft): return L("Верхній лівий кут", "Top left corner")
        case .corner(.topRight): return L("Верхній правий кут", "Top right corner")
        case .corner(.bottomLeft): return L("Нижній лівий кут", "Bottom left corner")
        case .corner(.bottomRight): return L("Нижній правий кут", "Bottom right corner")
        case .edge(.left): return L("Лівий край", "Left edge")
        case .edge(.right): return L("Правий край", "Right edge")
        case .edge(.top): return L("Верхній край", "Top edge")
        case .edge(.bottom): return L("Нижній край", "Bottom edge")
        }
    }
}

final class PadView: NSView {
    var fingers: [Touch] = [] { didSet { needsDisplay = true } }
    var mode = Setup.defaultID { didSet { needsDisplay = true } }
    var selected: Zone = .corner(.topLeft) { didSet { if oldValue != selected { unfold() } else { needsDisplay = true } } }
    var onSelect: ((Zone) -> Void)?
    private var hover: Zone?
    private var progress: CGFloat = 1
    private let ticker = Ticker()
    private let radius: CGFloat = 30

    /// Invisible buttons over the zones: mouse, keyboard and VoiceOver in one.
    private final class Hit: FlatButton {
        var onHover: ((Bool) -> Void)?
        override var hovered: Bool { didSet { onHover?(hovered) } }
        override var radius: CGFloat { 18 }
        override func draw(_ r: NSRect) {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for z in Zone.all {
            let b = Hit(z.title) { [weak self] in self?.onSelect?(z) }
            b.translatesAutoresizingMaskIntoConstraints = true
            b.frame = rect(z)
            b.onHover = { [weak self] on in
                guard let self = self else { return }
                if on { self.hover = z } else if self.hover == z { self.hover = nil }
                self.needsDisplay = true
            }
            addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func unfold() { ticker.run(0.4) { [weak self] p in self?.progress = p; self?.needsDisplay = true } }
    func finishAnimation() { ticker.stop(); progress = 1; needsDisplay = true }

    private func rect(_ z: Zone) -> NSRect {
        let w = bounds.width, h = bounds.height, cw: CGFloat = 200, ch: CGFloat = 112
        switch z {
        case .corner(let c):
            let left = c == .topLeft || c == .bottomLeft, top = c == .topLeft || c == .topRight
            return NSRect(x: left ? 0 : w - cw, y: top ? h - ch : 0, width: cw, height: ch)
        case .edge(.left): return NSRect(x: 0, y: ch, width: cw, height: h - ch * 2)
        case .edge(.right): return NSRect(x: w - cw, y: ch, width: cw, height: h - ch * 2)
        case .edge(.top): return NSRect(x: cw, y: h - ch, width: w - cw * 2, height: ch)
        case .edge(.bottom): return NSRect(x: cw, y: 0, width: w - cw * 2, height: ch)
        }
    }

    private func ink(_ slot: Slot, _ alpha: CGFloat) -> NSColor {
        let own = mode == Setup.defaultID || Store.shared.setup.isOwn(slot, in: mode)
        return NSColor(white: 1, alpha: own ? alpha : alpha * 0.62)
    }

    /// 0 idle, higher when pointed at, chosen or touched on the real trackpad.
    private func heat(_ z: Zone) -> CGFloat {
        for f in fingers where f.state == 3 || f.state == 4 {
            let p = CGPoint(x: CGFloat(f.x) * bounds.width, y: CGFloat(f.y) * bounds.height)
            switch z {
            case .corner: if rect(z).insetBy(dx: 48, dy: 22).union(cornerTip(z)).contains(p) { return 1 }
            case .edge(let s):
                let w = CGFloat(Config.edgeWidth), h = CGFloat(Config.edgeHeight)
                let x = CGFloat(f.x), y = CGFloat(f.y)
                let hit = s == .left ? x < w : s == .right ? x > 1 - w : s == .top ? y > 1 - h : y < h
                if hit && rect(z).contains(p) { return 1 }
            }
        }
        return z == selected ? 0.75 : z == hover ? 0.4 : 0
    }

    private func cornerTip(_ z: Zone) -> NSRect {
        let r = rect(z)
        return NSRect(x: r.minX == 0 ? 0 : r.maxX - 90, y: r.minY == 0 ? 0 : r.maxY - 66, width: 90, height: 66)
    }

    override func draw(_ dirtyRect: NSRect) {
        let setup = Store.shared.setup
        let w = bounds.width, h = bounds.height
        let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(starting: NSColor(srgbRed: 0.125, green: 0.145, blue: 0.175, alpha: 1),
                   ending: NSColor(srgbRed: 0.085, green: 0.10, blue: 0.125, alpha: 1))?.draw(in: bounds, angle: -90)

        for side in Side.allCases {
            let a = setup.resolve(.edge(side), in: mode), hot = heat(.edge(side))
            let vertical = side.isVertical
            let color = Palette.color(for: a), used = a.id != "none"
            let c: CGPoint
            switch side {
            case .left: c = CGPoint(x: 0, y: h / 2)
            case .right: c = CGPoint(x: w, y: h / 2)
            case .top: c = CGPoint(x: w / 2, y: h)
            case .bottom: c = CGPoint(x: w / 2, y: 0)
            }
            let long: CGFloat = vertical ? 96 : 120
            if used || hot > 0 {
                drawGlow(center: c, rx: vertical ? 190 : 210, ry: vertical ? 170 : 130, color: color,
                         alpha: (used ? (color == .white ? 0.2 : 0.42) : 0.06) + 0.26 * hot)
            }
            let bar = vertical ? NSRect(x: c.x - 4, y: c.y - long, width: 8, height: long * 2)
                               : NSRect(x: c.x - long, y: c.y - 4, width: long * 2, height: 8)
            color.withAlphaComponent(used ? 0.85 + 0.15 * hot : 0.14 + 0.4 * hot).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 4, yRadius: 4).fill()
        }
        for corner in Corner.allCases {
            let z = Zone.corner(corner), hot = heat(z)
            let used = [Slot.tap(corner), .double(corner), .hold(corner)].contains { setup.resolve($0, in: mode).id != "none" }
            let left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
            drawGlow(center: CGPoint(x: left ? 0 : w, y: top ? h : 0), rx: 200, ry: 150,
                     color: hot > 0.5 ? Palette.amber : .white, alpha: (used ? 0.17 : 0.05) + 0.3 * hot)
        }

        var openFan: FanArt?
        if case .corner(let c) = selected {
            let hold = setup.resolve(.hold(c), in: mode)
            if hold.id == "fan", let items = hold.items, !items.isEmpty {
                openFan = FanArt(corner: c, items: items, pick: nil, progress: progress, radius: 206, node: 15, fontSize: 12.5, dense: 0.5)
            }
        }
        // The open fan needs the room of the edge label next to it.
        for side in Side.allCases where openFan == nil || side.isVertical || (side == .top) != openFan!.top { drawEdgeLabel(side, setup) }
        for c in Corner.allCases where openFan?.corner != c { drawCornerLabel(c, setup) }
        if let fan = openFan {
            fan.draw(cornerAt: CGPoint(x: fan.left ? 0 : w, y: fan.top ? h : 0))
        }

        for f in fingers where f.state == 3 || f.state == 4 {
            let p = CGPoint(x: CGFloat(f.x) * w, y: CGFloat(f.y) * h)
            drawGlow(center: p, rx: 64, ry: 64, color: .white, alpha: 0.5)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // A thin lit rim, as on real glass.
        let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        NSColor(white: 1, alpha: 0.12).setStroke()
        rim.lineWidth = 1
        rim.stroke()
    }

    private func drawEdgeLabel(_ side: Side, _ setup: Setup) {
        let slot = Slot.edge(side), a = setup.resolve(slot, in: mode)
        let align: NSTextAlignment = side == .left ? .left : side == .right ? .right : .center
        let x: CGFloat = side == .left ? 24 : side == .right ? bounds.width - 24 : bounds.midX
        let y: CGFloat = side == .top ? bounds.height - 40 : side == .bottom ? 40 : bounds.midY
        let font = appFont(15, .semibold)
        if a.id == "pair", let items = a.items, items.count == 2 {
            for (i, item) in items.enumerated() {
                drawText("\(side.directions[i].arrow)  \(item.title)", font, ink(slot, item.id == "none" ? 0.4 : 1),
                         at: CGPoint(x: x, y: y + (i == 0 ? 11 : -11)), align: align, maxWidth: 190)
            }
        } else if a.id == "none" {
            drawText(L("Вільний край", "Free edge"), appFont(13, .medium), NSColor(white: 1, alpha: 0.5), at: CGPoint(x: x, y: y), align: align)
        } else {
            drawText(a.title, font, ink(slot, 1), at: CGPoint(x: x, y: y), align: align, maxWidth: 190)
        }
        let mid = setup.resolve(.mid(side), in: mode)
        if mid.id != "none" {
            drawText(L("тап: ", "tap: ") + mid.title, appFont(12, .medium), ink(.mid(side), 0.7),
                     at: CGPoint(x: x, y: y + (side == .bottom ? 34 : -34)), align: align, maxWidth: 190)
        }
    }

    private func drawCornerLabel(_ c: Corner, _ setup: Setup) {
        let left = c == .topLeft || c == .bottomLeft, top = c == .topLeft || c == .topRight
        let x: CGFloat = left ? 26 : bounds.width - 26
        let align: NSTextAlignment = left ? .left : .right
        let tap = setup.resolve(.tap(c), in: mode)
        var lines: [(text: String, font: NSFont, color: NSColor)] = []
        if tap.id != "none" { lines.append((tap.title, appFont(15, .semibold), ink(.tap(c), 1))) }
        for (slot, word) in [(Slot.double(c), L("двічі: ", "double: ")), (.hold(c), L("утримати: ", "hold: "))] {
            let a = setup.resolve(slot, in: mode)
            if a.id != "none" { lines.append((word + a.title, appFont(12, .medium), ink(slot, 0.7))) }
        }
        if lines.isEmpty {
            lines = [(L("Вільний кут", "Free corner"), appFont(13, .medium), NSColor(white: 1, alpha: 0.5))]
        }
        // Lines keep their distance from the edge of the trackpad, however many there are.
        let first: CGFloat = top ? bounds.height - 34 : 32 + CGFloat(lines.count - 1) * 22
        for (i, line) in lines.enumerated() {
            drawText(line.text, line.font, line.color, at: CGPoint(x: x, y: first - CGFloat(i) * 22), align: align, maxWidth: 170)
        }
    }
}
