// Dotork: gesture logic with no system calls, covered by Tests/main.swift.
// Trackpad coordinates are normalised: x 0 = left, y 0 = bottom.
// Based on Rimshot by millerroman (MIT), see LICENSE.
import Foundation

enum Config {
    /// How big the zones are, from the slider in the settings: 1 is the usual size.
    static var zoneScale: Float = 1 { didSet { zoneScale = min(max(zoneScale, 0.7), 1.5) } }
    static var edgeWidth: Float { 0.12 * zoneScale }     // left and right strips
    static var edgeHeight: Float { 0.14 * zoneScale }    // top and bottom strips
    static let holdTime: Double = 0.55
    static let stepDistance: Float = 0.06  // travel per key press in step mode
    static let fanDeadZone: Float = 0.06   // closer to the starting point than this: nothing chosen
    static let padAspect: Float = 1.5      // width / height of the trackpad
    static var cornerSize: Float { 0.15 * zoneScale }
    static let activationDistance: Float = 0.04
    static let tapMaxTime: Double = 0.25
    static let tapMaxMove: Float = 0.03
    static let doubleTapWindow: Double = 0.3  // a second tap in the same corner this soon is a double tap
    static let doubleTapGrace: Double = 0.06  // extra wait before the single action, so a tap on the limit cannot run both
    static let typingGuard: Double = 0.6      // ignore the trackpad right after typing
    static let clickSuppress: Double = 0.4    // swallow the tap-to-click that follows a corner tap
    static let smoothing: Double = 0.05
}

enum Side: String, CaseIterable {
    case left, right, top, bottom
    var isVertical: Bool { self == .left || self == .right }
}
enum Corner: String, CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }

struct Touch: Equatable {
    let id: Int32
    let state: Int32  // 3 = touch started, 4 = finger on the pad
    let x: Float
    let y: Float
}

struct Context {
    var secondsSinceTyping: Double = .infinity
    var buttonDown = false   // a physical click is a click, never a corner tap
}

enum GestureEvent: Equatable {
    case began(Side)
    case slide(Side, Float)  // travel along the edge, fraction of the pad; up and right are positive
    case tap(Corner)
    case edgeTap(Side)       // a tap in the middle third of an edge, only for edges in `tapEdges`
    case doubleTap(Corner)   // only for corners in `doubleCorners`; the first tap still comes as `.tap`
    case hold(Corner)
    case fanOpen(Corner)
    case fanPick(Int?)       // the highlighted item changed
    case fanClose(Int?)      // nil: cancelled
    case ended
}

final class GestureRecognizer {
    var enabled = true
    var speed: Float = 0.9          // 1.0 = the whole pad moves a level 0→100 %
    var activeCorners: Set<Corner> = Set(Corner.allCases)   // corners with a tap action
    var holdCorners: Set<Corner> = []
    var doubleCorners: Set<Corner> = []   // corners with a double-tap action
    var tapEdges: Set<Side> = []          // edges with an action for a tap in their middle
    var activeEdges: Set<Side> = [.left, .right]
    var fans: [Corner: Int] = [:]   // corners whose hold opens a fan, with its number of items
    var fanOnPress = true
    var isFanOpen: Bool { track?.fan != nil }
    /// Finger position along the active edge, 0…1.
    private(set) var position: Float = 0
    var now: () -> Double = { CFAbsoluteTimeGetCurrent() }

    private(set) var suppressUntil: Double = 0
    var isActive: Bool { track?.active == true }
    var shouldSwallowClick: Bool { now() < suppressUntil }

    private struct Track {
        var id: Int32
        var sides: [Side] = []      // edges this touch may still turn into a swipe on
        var side: Side?
        var corner: Corner?
        var edgeTap: Side?         // a tap here would be a tap in the middle of this edge
        var pressCorner: Corner?    // survives the button going down
        var fan: Corner?
        var pick: Int?
        var x: Float = 0, y: Float = 0
        var startX: Float, startY: Float, last: Float = 0
        var startTime: Double
        var maxMove: Float = 0
        var active = false
    }

    private var track: Track?
    private var blocked = false  // set by a second finger until every finger is lifted
    private var lastTap: (corner: Corner, time: Double)?

    func handle(_ touches: [Touch], time: Double, context: Context = Context()) -> [GestureEvent] {
        var out: [GestureEvent] = []
        let down = touches.filter { $0.state == 3 || $0.state == 4 }
        if down.count > 1 { blocked = true }

        if down.isEmpty {
            if track?.fan != nil { out.append(.fanClose(blocked || !enabled ? nil : track?.pick)); track = nil }
            if !blocked, enabled, let corner = tappedCorner(time: time) {
                suppressUntil = now() + Config.clickSuppress
                if let last = lastTap, last.corner == corner, time - last.time <= Config.doubleTapWindow {
                    lastTap = nil
                    out.append(.doubleTap(corner))
                } else {
                    lastTap = doubleCorners.contains(corner) ? (corner: corner, time: time) : nil
                    out.append(.tap(corner))
                }
            } else if !blocked, enabled, let side = tappedEdge(time: time) {
                suppressUntil = now() + Config.clickSuppress
                lastTap = nil
                out.append(.edgeTap(side))
            }
            finish(&out)
            blocked = false
            return out
        }
        guard enabled, !blocked else {
            if track?.fan != nil { out.append(.fanClose(nil)) }
            finish(&out)
            return out
        }
        let t = down[0]

        guard var tr = track, tr.id == t.id else {
            finish(&out)
            track = begin(t, time: time, context: context)
            return out
        }

        if let c = tr.fan {
            let pick = choice(from: tr, to: t, corner: c)
            if pick != tr.pick { tr.pick = pick; out.append(.fanPick(pick)) }
            track = tr
            return out
        }
        tr.x = t.x
        tr.y = t.y
        tr.maxMove = max(tr.maxMove, abs(t.x - tr.startX), abs(t.y - tr.startY))
        if tr.maxMove > Config.fanDeadZone { tr.pressCorner = nil }
        if context.buttonDown || tr.maxMove > Config.tapMaxMove { tr.corner = nil; tr.edgeTap = nil }
        if context.buttonDown && !tr.active { tr.sides = [] }

        if let c = tr.corner, holdCorners.contains(c) || fans[c] != nil, time - tr.startTime >= Config.holdTime {
            if fans[c] != nil { open(&tr, c, &out) } else { out.append(.hold(c)) }
            tr.corner = nil
            tr.sides = []
        }

        if let side = tr.side {
            let now = side.isVertical ? t.y : t.x
            position = now
            let delta = now - tr.last
            if abs(delta) > 0.002 {
                tr.last = now
                out.append(.slide(side, delta * speed))
            }
        } else if !tr.sides.isEmpty {
            let dx = abs(t.x - tr.startX), dy = abs(t.y - tr.startY)
            if max(dx, dy) >= Config.activationDistance {
                let vertical = dy > dx
                if let side = tr.sides.first(where: { $0.isVertical == vertical }), max(dx, dy) > min(dx, dy) * 2 {
                    tr.side = side
                    tr.sides = []
                    tr.active = true
                    tr.last = vertical ? t.y : t.x
                    position = tr.last
                    out.append(.began(side))
                } else {
                    tr.sides = []                   // ordinary pointing
                }
            }
        }
        track = tr
        return out
    }

    /// The trackpad was pressed down. True (with `.fanOpen`) when that press belongs to Dotork.
    func press() -> [GestureEvent]? {
        guard enabled, fanOnPress, !blocked, var tr = track, !tr.active else { return nil }
        if tr.fan != nil { return [] }
        guard let c = tr.pressCorner, fans[c] != nil else { return nil }
        var out: [GestureEvent] = []
        open(&tr, c, &out)
        track = tr
        return out
    }

    /// The press turned out to be an ordinary click: forget the fan until the finger lifts.
    func dismissFan() {
        track?.fan = nil
        track?.pressCorner = nil
    }

    private func open(_ tr: inout Track, _ c: Corner, _ out: inout [GestureEvent]) {
        tr.fan = c
        tr.startX = tr.x            // choose relative to where the finger is now
        tr.startY = tr.y
        tr.corner = nil
        tr.sides = []
        out.append(.fanOpen(c))
    }

    /// The quarter circle pointing into the pad is cut into equal sectors, counted from the top or bottom edge.
    private func choice(from tr: Track, to t: Touch, corner: Corner) -> Int? {
        guard let count = fans[corner], count > 0 else { return nil }
        let left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
        let u = (t.x - tr.startX) * (left ? 1 : -1) * Config.padAspect
        let v = (t.y - tr.startY) * (top ? -1 : 1)
        guard (u * u + v * v).squareRoot() >= Config.fanDeadZone, u > -0.05, v > -0.05 else { return nil }
        let angle = atan2(max(0, v), max(0, u)) / (.pi / 2)
        return min(count - 1, Int(angle * Float(count)))
    }

    private func begin(_ t: Touch, time: Double, context: Context) -> Track {
        var tr = Track(id: t.id, startX: t.x, startY: t.y, startTime: time)
        tr.x = t.x
        tr.y = t.y
        guard context.secondsSinceTyping >= Config.typingGuard else { return tr }
        let cornerX = t.x < Config.cornerSize || t.x > 1 - Config.cornerSize
        let cornerY = t.y < Config.cornerSize || t.y > 1 - Config.cornerSize
        if cornerX && cornerY {
            let left = t.x < 0.5, top = t.y > 0.5
            tr.pressCorner = top ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight)
        }
        guard !context.buttonDown else { return tr }
        if t.x < Config.edgeWidth { tr.sides.append(.left) } else if t.x > 1 - Config.edgeWidth { tr.sides.append(.right) }
        if t.y > 1 - Config.edgeHeight { tr.sides.append(.top) } else if t.y < Config.edgeHeight { tr.sides.append(.bottom) }
        tr.sides = tr.sides.filter(activeEdges.contains)
        let left = t.x < Config.cornerSize, right = t.x > 1 - Config.cornerSize
        let top = t.y > 1 - Config.cornerSize, bottom = t.y < Config.cornerSize
        if top && left { tr.corner = .topLeft }
        if top && right { tr.corner = .topRight }
        if bottom && left { tr.corner = .bottomLeft }
        if bottom && right { tr.corner = .bottomRight }
        if let c = tr.corner, !activeCorners.contains(c), !doubleCorners.contains(c), !holdCorners.contains(c), fans[c] == nil {
            tr.corner = nil
        }
        if !(left || right) || !(top || bottom) {      // not in a corner: maybe the middle of an edge
            let middle: (Float) -> Bool = { $0 > 1.0 / 3 && $0 < 2.0 / 3 }
            if t.x < Config.edgeWidth, middle(t.y) { tr.edgeTap = .left }
            else if t.x > 1 - Config.edgeWidth, middle(t.y) { tr.edgeTap = .right }
            else if t.y > 1 - Config.edgeHeight, middle(t.x) { tr.edgeTap = .top }
            else if t.y < Config.edgeHeight, middle(t.x) { tr.edgeTap = .bottom }
            if let s = tr.edgeTap, !tapEdges.contains(s) { tr.edgeTap = nil }
        }
        return tr
    }

    private func tappedCorner(time: Double) -> Corner? {
        guard let tr = track, !tr.active, let corner = tr.corner,
              activeCorners.contains(corner) || doubleCorners.contains(corner),
              tr.maxMove <= Config.tapMaxMove, time - tr.startTime <= Config.tapMaxTime else { return nil }
        return corner
    }

    private func tappedEdge(time: Double) -> Side? {
        guard let tr = track, !tr.active, let side = tr.edgeTap, tapEdges.contains(side),
              tr.maxMove <= Config.tapMaxMove, time - tr.startTime <= Config.tapMaxTime else { return nil }
        return side
    }

    private func finish(_ out: inout [GestureEvent]) {
        if track?.active == true { out.append(.ended) }
        track = nil
    }
}

/// Turns travel along an edge into whole key presses.
struct Stepper {
    private var rest: Float = 0

    mutating func add(_ delta: Float) -> Int {
        rest += delta
        let steps = Int(rest / Config.stepDistance)
        rest -= Float(steps) * Config.stepDistance
        return steps
    }
}

/// A swipe that means one action: fires once, as soon as the direction is clear.
struct Flick {
    private var travel: Float = 0
    private var fired = false

    /// +1 for up or right, −1 for down or left, 0 for "not yet" and "already done".
    mutating func add(_ delta: Float) -> Int {
        guard !fired else { return 0 }
        travel += delta
        guard abs(travel) >= Config.stepDistance else { return 0 }
        fired = true
        return travel > 0 ? 1 : -1
    }
}

/// Exponential smoothing so brightness does not jump with every trackpad frame.
struct Smoother {
    private(set) var current: Float
    private(set) var target: Float

    init(value: Float) { current = value; target = value }

    var settled: Bool { current == target }

    mutating func add(_ delta: Float) { target = min(1, max(0, target + delta)) }

    mutating func step(dt: Double) -> Float {
        current += (target - current) * Float(1 - exp(-max(0, dt) / Config.smoothing))
        if abs(target - current) < 0.0005 { current = target }
        return current
    }
}
