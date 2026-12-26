import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1; print("✖ \(name)") }
}
func t(_ x: Float, _ y: Float, id: Int32 = 1) -> Touch { Touch(id: id, state: 4, x: x, y: y) }

func run(_ frames: [([Touch], Double)], context: Context = Context(),
         configure: (GestureRecognizer) -> Void = { _ in }) -> [GestureEvent] {
    let r = GestureRecognizer()
    r.speed = 1
    configure(r)
    return frames.flatMap { r.handle($0.0, time: $0.1, context: context) }
}

let swipe: [([Touch], Double)] = [([t(0.05, 0.4)], 0), ([t(0.05, 0.46)], 0.02), ([t(0.05, 0.56)], 0.04), ([], 0.06)]
let s = run(swipe)
check("left swipe starts", s.first == .began(.left))
check("left swipe slides up", s.contains { if case .slide(.left, let d) = $0 { return d > 0.09 }; return false })
check("left swipe ends", s.last == .ended)

check("right swipe", run([([t(0.97, 0.6)], 0), ([t(0.97, 0.5)], 0.02), ([], 0.04)]).first == .began(.right))
check("middle of the pad is ignored", run([([t(0.5, 0.3)], 0), ([t(0.5, 0.7)], 0.02), ([], 0.04)]).isEmpty)
check("horizontal move from the edge is ignored",
      run([([t(0.05, 0.5)], 0), ([t(0.2, 0.5)], 0.02), ([t(0.2, 0.8)], 0.04), ([], 0.06)]).isEmpty)

for (name, x, y, c) in [("top left", Float(0.05), Float(0.95), Corner.topLeft), ("top right", 0.95, 0.95, .topRight),
                        ("bottom left", 0.05, 0.05, .bottomLeft), ("bottom right", 0.95, 0.05, .bottomRight)] {
    check("\(name) tap", run([([t(x, y)], 0), ([], 0.1)]) == [.tap(c)])
}
check("long touch is not a tap", run([([t(0.05, 0.95)], 0), ([t(0.05, 0.95)], 0.4), ([], 0.5)]).isEmpty)
check("moved touch is not a tap", run([([t(0.05, 0.95)], 0), ([t(0.11, 0.95)], 0.05), ([], 0.1)]).isEmpty)
check("tap right after typing is ignored",
      run([([t(0.05, 0.05)], 0), ([], 0.1)], context: Context(secondsSinceTyping: 0.2)).isEmpty)
check("physical click is not a tap",
      run([([t(0.05, 0.05)], 0), ([], 0.1)], context: Context(buttonDown: true)).isEmpty)
check("unused corner does nothing",
      run([([t(0.05, 0.95)], 0), ([], 0.1)], configure: { $0.activeCorners = [] }).isEmpty)
check("two fingers block a tap",
      run([([t(0.05, 0.95)], 0), ([t(0.05, 0.95), t(0.5, 0.5, id: 2)], 0.02), ([t(0.05, 0.95)], 0.04), ([], 0.06)]).isEmpty)
check("disabled does nothing", run(swipe, configure: { $0.enabled = false }).isEmpty)

let r = GestureRecognizer()
var clock = 100.0
r.now = { clock }
_ = r.handle([t(0.05, 0.95)], time: 0)
check("a resting finger does not swallow clicks", !r.shouldSwallowClick)
_ = r.handle([], time: 0.1)
check("tap swallows the next click", r.shouldSwallowClick)
clock += 1
check("and only for a moment", !r.shouldSwallowClick)

let all: (GestureRecognizer) -> Void = { $0.activeEdges = Set(Side.allCases) }
let topSwipe: [([Touch], Double)] = [([t(0.4, 0.95)], 0), ([t(0.47, 0.95)], 0.02), ([t(0.6, 0.95)], 0.04), ([], 0.06)]
check("top edge swipes sideways", run(topSwipe, configure: all).first == .began(.top))
check("unused top edge stays free for pointing", run(topSwipe).isEmpty)
check("from a corner the direction picks the edge: across",
      run([([t(0.05, 0.95)], 0), ([t(0.12, 0.95)], 0.02), ([], 0.04)], configure: all).first == .began(.top))
check("from a corner the direction picks the edge: down",
      run([([t(0.05, 0.95)], 0), ([t(0.05, 0.85)], 0.02), ([], 0.04)], configure: all).first == .began(.left))
check("diagonal is ordinary pointing",
      run([([t(0.05, 0.95)], 0), ([t(0.11, 0.88)], 0.02), ([t(0.11, 0.6)], 0.04), ([], 0.06)], configure: all).isEmpty)

let held: [([Touch], Double)] = [([t(0.05, 0.05)], 0), ([t(0.05, 0.05)], 0.6), ([t(0.05, 0.05)], 0.8), ([], 1.0)]
check("hold fires once", run(held, configure: { $0.holdCorners = [.bottomLeft] }) == [.hold(.bottomLeft)])
check("hold without an action does nothing", run(held).isEmpty)
check("a hold-only corner has no tap",
      run([([t(0.05, 0.05)], 0), ([], 0.1)], configure: { $0.activeCorners = []; $0.holdCorners = [.bottomLeft] }).isEmpty)

let fan: (GestureRecognizer) -> Void = { $0.fans = [.topLeft: 4] }
let opened: [([Touch], Double)] = [([t(0.05, 0.95)], 0), ([t(0.05, 0.95)], 0.6)]
check("holding a fan corner opens it", run(opened, configure: fan) == [.fanOpen(.topLeft)])
check("moving across picks the first", run(opened + [([t(0.25, 0.94)], 0.7), ([], 0.8)], configure: fan).last == .fanClose(0))
check("moving down picks the last", run(opened + [([t(0.06, 0.75)], 0.7), ([], 0.8)], configure: fan).last == .fanClose(3))
check("going back cancels", run(opened + [([t(0.25, 0.94)], 0.7), ([t(0.05, 0.95)], 0.8), ([], 0.9)],
                                configure: fan).last == .fanClose(nil))
check("a second finger cancels", run(opened + [([t(0.25, 0.94)], 0.7), ([t(0.25, 0.94), t(0.5, 0.5, id: 2)], 0.8), ([], 0.9)],
                                     configure: fan).last == .fanClose(nil))
check("a fan corner keeps its tap", run([([t(0.05, 0.95)], 0), ([], 0.1)], configure: fan) == [.tap(.topLeft)])
for (c, x, y, ax, ay) in [(Corner.topRight, Float(0.95), Float(0.95), Float(0.75), Float(0.95)),
                          (.bottomLeft, 0.05, 0.05, 0.25, 0.05), (.bottomRight, 0.95, 0.05, 0.75, 0.05)] {
    check("fan mirrors for \(c.rawValue)", run([([t(x, y)], 0), ([t(x, y)], 0.6), ([t(ax, ay)], 0.7), ([], 0.8)],
                                               configure: { $0.fans = [c: 4] }).last == .fanClose(0))
}
let pressed = GestureRecognizer()
pressed.fans = [.bottomRight: 3]
_ = pressed.handle([t(0.95, 0.05)], time: 0)
_ = pressed.handle([t(0.95, 0.05)], time: 0.05, context: Context(buttonDown: true))
check("pressing a fan corner opens it", pressed.press() == [.fanOpen(.bottomRight)])
check("pressing again stays ours", pressed.press() == [])
check("release without moving cancels", pressed.handle([], time: 0.4) == [.fanClose(nil)])
_ = pressed.handle([t(0.5, 0.5, id: 3)], time: 1)
check("a press elsewhere is a normal click", pressed.press() == nil)
_ = pressed.handle([], time: 1.1)
_ = pressed.handle([t(0.05, 0.05, id: 4)], time: 2)
check("a press in a corner without a fan is a normal click", pressed.press() == nil)
_ = pressed.handle([], time: 2.1)
_ = pressed.handle([t(0.95, 0.05, id: 5)], time: 3)
_ = pressed.press()
pressed.dismissFan()
check("a plain click drops the fan", !pressed.isFanOpen && pressed.handle([], time: 3.1).isEmpty)
for slot in [Slot.holdTL, .holdTR, .holdBL, .holdBR] {
    for (mode, setup) in [("default", Setup.factory().profiles[0]), ("resolve", Setup.resolveProfile(id: "x"))] {
        if let a = setup.slots[slot.rawValue] {
            check("\(mode) \(slot.rawValue) is a fan that fits", a.id == "fan" && (2...Assignment.maxFan).contains(a.items!.count))
        } else {
            check("\(mode) \(slot.rawValue) has a fan", mode == "resolve" && slot == .holdTL)
        }
    }
}

var stepper = Stepper()
check("short travel presses nothing", stepper.add(0.05) == 0)
check("travel adds up", stepper.add(0.02) == 1)
check("back travel goes negative", stepper.add(-0.14) == -2)

var flick = Flick()
check("a flick waits for travel", flick.add(0.03) == 0)
check("a flick fires its direction", flick.add(-0.1) == -1)
check("a flick fires once", flick.add(-0.5) == 0)
let pair = Assignment.pair(Assignment(id: "app", path: "/Applications/Safari.app"), Assignment(id: "pause"))
check("a pair names both actions", pair.title.hasPrefix("Safari / "))
check("a pair survives saving", try! JSONDecoder().decode(Assignment.self, from: JSONEncoder().encode(pair)) == pair)

var setup = Setup.factory()
check("factory corner", setup.resolve(.tapTL, in: Setup.defaultID).id == "pause")
check("a new user gets one mode", setup.profiles.count == 1 && setup.pinned == nil)
check("nothing in it needs our other apps", !setup.profiles[0].slots.values.contains { a in
    ([a] + (a.items ?? [])).contains { x in ["shepit", "kadr", "bufer"].contains { x.id.hasPrefix($0) } } })
check("an added app starts empty", Setup.newProfile(id: "a.b", name: "X").slots.isEmpty)
check("every action has a name and a symbol", Assignment.tapGroups.flatMap(\.ids).allSatisfy {
    Assignment(id: $0).symbol != "minus" && Assignment(id: $0).title != Assignment.none.title })
setup.add(Profile(id: "a.b.editor", name: "Editor", slots: [:]))
check("a new mode inherits", setup.resolve(.edgeRight, in: "a.b.editor").id == "volume")
setup.set(.step(.frames), for: .edgeRight, in: "a.b.editor")
check("a mode overrides", setup.resolve(.edgeRight, in: "a.b.editor").id == "step")
check("and leaves the default alone", setup.resolve(.edgeRight, in: Setup.defaultID).id == "volume")
setup.set(nil, for: .edgeRight, in: "a.b.editor")
check("inherit again", setup.resolve(.edgeRight, in: "a.b.editor").id == "volume")
check("app picks its mode", setup.profileID(for: "a.b.editor") == "a.b.editor")
check("other apps get the default", setup.profileID(for: "a.b.other") == Setup.defaultID)
setup.pinned = "a.b.editor"
check("a pinned mode wins", setup.profileID(for: "a.b.other") == "a.b.editor")
setup.remove("a.b.editor")
check("removing a mode unpins it", setup.pinned == nil && setup.profileID(for: "a.b.editor") == Setup.defaultID)
let copy = try! JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(Setup.factory()))
check("setup survives saving", copy == Setup.factory())
check("shortcut label", Shortcut(code: 6, flags: Shortcut.command | Shortcut.shift).label == "⇧⌘Z")

// Double taps (1.1)
let dbl: (GestureRecognizer) -> Void = { $0.doubleCorners = [.topLeft] }
let tapTwice: [([Touch], Double)] = [([t(0.05, 0.95)], 0), ([], 0.08), ([t(0.05, 0.95, id: 2)], 0.2), ([], 0.28)]
check("two quick taps make a double tap", run(tapTwice, configure: dbl) == [.tap(.topLeft), .doubleTap(.topLeft)])
check("without a double action they stay two taps", run(tapTwice) == [.tap(.topLeft), .tap(.topLeft)])
check("slow taps stay single",
      run([([t(0.05, 0.95)], 0), ([], 0.08), ([t(0.05, 0.95, id: 2)], 0.6), ([], 0.68)], configure: dbl)
      == [.tap(.topLeft), .tap(.topLeft)])
check("taps in two corners are not a double tap",
      run([([t(0.05, 0.95)], 0), ([], 0.08), ([t(0.95, 0.95, id: 2)], 0.2), ([], 0.28)],
          configure: { $0.doubleCorners = [.topLeft, .topRight] }) == [.tap(.topLeft), .tap(.topRight)])
check("a third tap starts over",
      run(tapTwice + [([t(0.05, 0.95, id: 3)], 0.4), ([], 0.48)], configure: dbl)
      == [.tap(.topLeft), .doubleTap(.topLeft), .tap(.topLeft)])
check("a double-only corner still taps",
      run(tapTwice, configure: { $0.activeCorners = []; $0.doubleCorners = [.topLeft] })
      == [.tap(.topLeft), .doubleTap(.topLeft)])
check("double slots are their own", Slot.double(.bottomRight).rawValue == "doubleBR" && Slot.double(.topLeft) != Slot.tap(.topLeft))

// A tap in the middle third of an edge (1.1)
let midLeft: (GestureRecognizer) -> Void = { $0.tapEdges = [.left] }
let tapMidLeft: [([Touch], Double)] = [([t(0.05, 0.5)], 0), ([], 0.1)]
check("a tap in the middle of the left edge", run(tapMidLeft, configure: midLeft) == [.edgeTap(.left)])
check("only where an action is set", run(tapMidLeft).isEmpty)
check("the outer thirds of an edge are not a tap", run([([t(0.05, 0.3)], 0), ([], 0.1)], configure: midLeft).isEmpty)
check("a tap in the middle of the top edge",
      run([([t(0.5, 0.95)], 0), ([], 0.1)], configure: { $0.tapEdges = [.top] }) == [.edgeTap(.top)])
check("a corner is not an edge", run([([t(0.05, 0.95)], 0), ([], 0.1)], configure: { $0.tapEdges = Set(Side.allCases); $0.activeCorners = [] }).isEmpty)
check("moving makes it a swipe, not a tap",
      !run([([t(0.05, 0.45)], 0), ([t(0.05, 0.5)], 0.02), ([t(0.05, 0.58)], 0.04), ([], 0.06)],
           configure: { $0.tapEdges = [.left]; $0.activeEdges = [.left] }).contains(.edgeTap(.left)))
check("a long touch is not a tap", run([([t(0.05, 0.5)], 0), ([t(0.05, 0.5)], 0.5), ([], 0.6)], configure: midLeft).isEmpty)
check("a click is not a tap", run(tapMidLeft, context: Context(buttonDown: true), configure: midLeft).isEmpty)
check("middle slots are their own", Slot.mid(.left).rawValue == "midLeft" && Slot.mid(.bottom).rawValue == "midBottom")

// Chains (1.1)
let chain = Assignment.chain([Assignment(id: "pause"), Assignment(id: "url", text: "https://example.com")])
check("a chain survives saving", try! JSONDecoder().decode(Assignment.self, from: JSONEncoder().encode(chain)) == chain)
check("a chain is named by its steps", chain.title.contains("→"))
check("an empty chain still has a name", !Assignment.chain([]).title.isEmpty)
check("a named chain keeps its name", Assignment.chain([Assignment(id: "pause")], "Ранок").title == "Ранок")
check("an actions-folder item is named by its file", Assignment(id: "action", path: "/x/Нотатка дня.sh").title == "Нотатка дня")

check("a chain with a capture is a capture", Assignment.chain([Assignment(id: "pause"), Assignment(id: "shot.area")]).isCapture)
check("a chain without one is not", !chain.isCapture)
var shared = Setup.factory()
let quiet = shared.programs
shared.set(.chain([Assignment(id: "script", text: "ls"), Assignment(id: "action", path: "/x/a.sh")]), for: .midLeft, in: Setup.defaultID)
check("programs inside a chain are counted", shared.programs == quiet + 2)
check("settings without the default mode are refused", !Setup(profiles: []).isUsable && shared.isUsable)

// Your own actions (1.1)
for a in [Assignment(id: "shortcut", text: "Daily note"), Assignment(id: "url", name: "Docs", text: "https://example.com/a"),
          Assignment(id: "script", text: "open -a Music"), Assignment(id: "file", path: "/Users/x/Notes.txt")] {
    check("\(a.id) survives saving", try! JSONDecoder().decode(Assignment.self, from: JSONEncoder().encode(a)) == a)
    check("\(a.id) has a symbol", a.symbol != "minus")
    check("\(a.id) needs no Accessibility", !a.needsAccessibility)
}
check("shortcut is named by its shortcut", Assignment(id: "shortcut", text: "Daily note").title == "Daily note")
check("a link is named by its site", Assignment(id: "url", text: "https://example.com/a").title == "example.com")
check("a label wins", Assignment(id: "url", name: "Docs", text: "https://example.com").title == "Docs")
check("a long command is shortened", Assignment(id: "script", text: String(repeating: "x", count: 60)).title.count == 28)
check("a file is named by its file", Assignment(id: "file", path: "/Users/x/Notes.txt").title == "Notes.txt")
check("space keys need Accessibility", Assignment(id: "space.next").needsAccessibility)
let old = #"{"profiles":[{"id":"default","name":"Default","slots":{"tapTL":{"id":"pause","keys":[]}}}]}"#
let decoded = try? JSONDecoder().decode(Setup.self, from: Data(old.utf8))
check("settings from 1.0 still load", decoded?.resolve(.tapTL, in: Setup.defaultID).id == "pause")
check("and have no double taps", decoded?.resolve(.doubleTL, in: Setup.defaultID).id == "none")

var sm = Smoother(value: 0.5)
sm.add(0.9)
check("target is clamped", sm.target == 1)
for _ in 0..<200 { _ = sm.step(dt: 0.008) }
check("smoother settles", sm.settled)

// Third batch: toggle, typing, webhook, zone size
let toggle = Assignment.toggle([Assignment(id: "kadr.video"), Assignment(id: "pause")])
check("a toggle survives saving", try! JSONDecoder().decode(Assignment.self, from: JSONEncoder().encode(toggle)) == toggle)
check("a toggle is named by both actions", toggle.title.contains("⇄"))
check("an empty toggle still has a name", !Assignment.toggle([]).title.isEmpty)
check("a toggle with a key needs Accessibility", Assignment.toggle([Assignment(id: "app.close")]).needsAccessibility)
check("a toggle of a link does not", !Assignment.toggle([Assignment(id: "url", text: "x")]).needsAccessibility)
check("a webhook is counted as a program", Assignment(id: "webhook", text: "https://x").programs == 1)
check("a webhook is named by its host", Assignment(id: "webhook", text: "https://ha.local/api/webhook/x").title == "ha.local")
check("own text is named by the text", Assignment(id: "text", text: "Привіт").title == "Привіт")
for g in Assignment.tapGroups { for id in g.ids { check("\(id) has a name", Assignment(id: id).title != L("Нічого", "Nothing")) } }

// The macOS permission
func macOS(_ major: Int, _ minor: Int) -> OperatingSystemVersion { .init(majorVersion: major, minorVersion: minor, patchVersion: 0) }
check("a grant for chosen apps is not a full one", AppControl.resolve(trusted: true, allApps: false) == .chosenApps)
check("before 27.3 the permission covers every app", AppControl.resolve(trusted: true, allApps: nil) == .allApps)
check("no permission", AppControl.resolve(trusted: false, allApps: nil) == .none)
check("27.3 needs the guide", AppControl.needsGuide(macOS(27, 3)) && AppControl.needsGuide(macOS(28, 0)))
check("27.2 and 26.7 do not", !AppControl.needsGuide(macOS(27, 2)) && !AppControl.needsGuide(macOS(26, 7)))
check("the setting is named as on 26", AppControl.settingName(macOS(26, 7)).en == "Accessibility")
check("the setting is named as on 27.2", AppControl.settingName(macOS(27, 2)).en == "Device Control and Data Access")
check("the setting is named as on 27.3", AppControl.settingName(macOS(27, 3)).en == "System & App Protection Override")
check("closing a window is aimed at the app in front", Assignment(id: "app.close").targetsFrontApp)
check("a pause is not", !Assignment(id: "pause").targetsFrontApp)
check("opening an app is not", !Assignment(id: "app").targetsFrontApp)
check("a chain with a window move is", Assignment.toggle([Assignment(id: "pause"), Assignment(id: "win.left")]).targetsFrontApp)

Config.zoneScale = 1.3
check("bigger zones catch a tap further in",
      run([([t(0.17, 0.95)], 0), ([], 0.1)]) == [.tap(.topLeft)])
Config.zoneScale = 0.7
check("smaller zones let it go", run([([t(0.17, 0.95)], 0), ([], 0.1)]) != [.tap(.topLeft)])
Config.zoneScale = 9
check("zone size is kept sensible", Config.zoneScale == 1.5)
Config.zoneScale = 1

print(failures == 0 ? "Усі перевірки пройдено." : "Не пройдено: \(failures)")
exit(failures == 0 ? 0 : 1)
