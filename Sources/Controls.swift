// The few controls the settings window is built of. All are NSButtons, so the keyboard and VoiceOver work.
import Cocoa

class FlatButton: NSButton {
    var hovered = false { didSet { needsDisplay = true } }
    var onPress: (() -> Void)?

    init(_ title: String, _ onPress: (() -> Void)? = nil) {
        super.init(frame: .zero)
        self.title = title
        self.onPress = onPress
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(pressed)
        focusRingType = .exterior
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func pressed() { onPress?() }
    @objc func firePress() { onPress?() }

    var radius: CGFloat { 10 }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    func fill(_ alpha: CGFloat, _ color: NSColor = .white) {
        color.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

/// Text with an optional symbol or app icon.
final class Pill: FlatButton {
    var icon: NSImage? { didSet { invalidateIntrinsicContentSize() } }
    var symbol: String? { didSet { invalidateIntrinsicContentSize() } }
    var selected = false { didSet { needsDisplay = true; setAccessibilityValue(selected) } }
    var prominent = false
    private let label = appFont(13, .medium)

    override var radius: CGFloat { bounds.height / 2 }

    override var intrinsicContentSize: NSSize {
        let icons: CGFloat = icon != nil ? 22 : symbol != nil ? 22 : 0
        let words = title.isEmpty ? 0 : ceil(textSize(title, label).width) + 26
        return NSSize(width: title.isEmpty ? 32 : words + icons, height: 32)
    }

    override func draw(_ r: NSRect) {
        if prominent { fill(hovered ? 1 : 0.92, Palette.amber) }
        else if selected { fill(0.16) }
        else { fill(hovered ? 0.10 : title.isEmpty ? 0.05 : 0.0) }
        let ink: NSColor = prominent ? Palette.ink : NSColor(white: 1, alpha: selected ? 1 : 0.72)
        var x: CGFloat = title.isEmpty ? bounds.midX - 8 : 13
        if let icon = icon {
            icon.draw(in: NSRect(x: x - 3, y: bounds.midY - 9, width: 18, height: 18))
            x += 19
        } else if let symbol = symbol, let image = symbolImage(symbol, 12.5, .semibold, ink) {
            image.draw(at: CGPoint(x: x + 8 - image.size.width / 2, y: bounds.midY - image.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
            x += 22
        }
        if !title.isEmpty { drawText(title, label, ink, at: CGPoint(x: x, y: bounds.midY)) }
    }
    override var isFlipped: Bool { false }
}

/// One choice in the panel: a caption, the chosen action and an arrow that opens the menu.
final class ActionRow: FlatButton {
    var caption: String?
    var current = Assignment.none { didSet { needsDisplay = true } }
    var inherited = false
    var recording = false { didSet { needsDisplay = true } }
    var makeMenu: (() -> NSMenu)?

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: caption == nil ? 42 : 52) }
    override var isFlipped: Bool { false }

    override func pressed() {
        guard !recording, let menu = makeMenu?() else { return }
        menu.minimumWidth = bounds.width
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: self)
    }

    override func draw(_ r: NSRect) {
        fill(recording ? 0.16 : hovered ? 0.11 : 0.065, recording ? Palette.amber : .white)
        if recording {
            drawText(L("Натисни клавіші…", "Press the keys…"), appFont(14, .semibold), Palette.amber, at: CGPoint(x: 14, y: bounds.midY))
            drawText(L("Esc скасує", "Esc cancels"), appFont(11.5, .regular), NSColor(white: 1, alpha: 0.6),
                     at: CGPoint(x: bounds.maxX - 14, y: bounds.midY), align: .right)
            return
        }
        let empty = current.id == "none"
        let alpha: CGFloat = empty ? 0.5 : inherited ? 0.62 : 1
        if !empty { drawIcon(current, at: CGPoint(x: 25, y: bounds.midY), size: 14, color: Palette.color(for: current), alpha: alpha) }
        let x: CGFloat = empty ? 14 : 46
        let title = empty ? L("Обрати дію", "Choose an action") : current.title
        let room = bounds.width - x - 30
        if let caption = caption {
            drawText(caption, appFont(11.5, .medium), NSColor(white: 1, alpha: 0.6), at: CGPoint(x: x, y: bounds.midY + 10), maxWidth: room)
            drawText(title, appFont(14, .semibold), NSColor(white: 1, alpha: alpha), at: CGPoint(x: x, y: bounds.midY - 8), maxWidth: room)
        } else {
            drawText(title, appFont(14, .semibold), NSColor(white: 1, alpha: alpha), at: CGPoint(x: x, y: bounds.midY), maxWidth: room)
        }
        if let arrow = symbolImage("chevron.up.chevron.down", 10, .semibold, NSColor(white: 1, alpha: 0.45)) {
            arrow.draw(at: CGPoint(x: bounds.maxX - 14 - arrow.size.width, y: bounds.midY - arrow.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
}

/// Two or three exclusive choices side by side.
final class Segments: NSView {
    private var parts: [Segment] = []
    private final class Segment: FlatButton {
        var selected = false
        override var radius: CGFloat { 8 }
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 28) }
        override func draw(_ r: NSRect) {
            if selected { fill(0.17) } else if hovered { fill(0.06) }
            drawText(title, appFont(12.5, selected ? .semibold : .medium), NSColor(white: 1, alpha: selected ? 1 : 0.68),
                     at: CGPoint(x: bounds.midX, y: bounds.midY), align: .center)
        }
        override var isFlipped: Bool { false }
    }

    init(_ titles: [String], selected: Int, _ onPick: @escaping (Int) -> Void) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        for (i, t) in titles.enumerated() {
            let s = Segment(t) { onPick(i) }
            s.selected = i == selected
            s.setAccessibilityRole(.radioButton)
            s.setAccessibilityValue(i == selected ? 1 : 0)
            parts.append(s)
        }
        let row = NSStackView(views: parts)
        row.distribution = .fillEqually
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            row.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ r: NSRect) {
        NSColor(white: 0, alpha: 0.28).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

final class Switch: FlatButton {
    private(set) var isOn: Bool
    private let onChange: (Bool) -> Void

    init(_ title: String, _ on: Bool, _ onChange: @escaping (Bool) -> Void) {
        isOn = on
        self.onChange = onChange
        super.init(title)
        setAccessibilityRole(.checkBox)
        setAccessibilityValue(on ? 1 : 0)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: textSize(title, appFont(13, .medium)).width + 52, height: 28) }
    override var isFlipped: Bool { false }
    override func pressed() { set(!isOn); onChange(isOn) }
    func set(_ on: Bool) { isOn = on; setAccessibilityValue(on ? 1 : 0); needsDisplay = true }

    override func draw(_ r: NSRect) {
        drawText(title, appFont(13, .medium), NSColor(white: 1, alpha: 0.9), at: CGPoint(x: 0, y: bounds.midY),
                 maxWidth: bounds.width - 46)
        let track = NSRect(x: bounds.maxX - 36, y: bounds.midY - 10, width: 34, height: 20)
        (isOn ? Palette.amber : NSColor(white: 1, alpha: hovered ? 0.24 : 0.17)).setFill()
        NSBezierPath(roundedRect: track, xRadius: 10, yRadius: 10).fill()
        (isOn ? Palette.ink : NSColor.white).setFill()
        NSBezierPath(ovalIn: NSRect(x: isOn ? track.maxX - 18 : track.minX + 2, y: track.minY + 2, width: 16, height: 16)).fill()
    }
}

func makeLabel(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, _ alpha: CGFloat) -> NSTextField {
    let l = NSTextField(wrappingLabelWithString: text)
    l.font = appFont(size, weight)
    l.textColor = NSColor(white: 1, alpha: alpha)
    l.isSelectable = false
    l.translatesAutoresizingMaskIntoConstraints = false
    return l
}

final class ClosureItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, checked: Bool = false, icon: NSImage? = nil, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        image = icon
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
