// Developer checks, run from the command line on throwaway settings:
// `Dotork --demo [corner|edge|pair]` opens the window with sample settings for a screenshot,
// `--selftest` uses every choice of the settings window, `--snapshot <dir>` draws the interface into PNGs.
import Cocoa

@MainActor
func showcase(_ settings: SettingsWindow) {
    Store.shared.edit { s in
        s = Setup.factory()
        s.set(.pair(Assignment(id: "mission"), Assignment(id: "desktop")), for: .edgeTop, in: Setup.defaultID)
    }
    settings.touched()
    settings.select(Setup.defaultID)
    let zone: Zone = CommandLine.arguments.contains("pair") ? .edge(.top)
        : CommandLine.arguments.contains("edge") ? .edge(.right) : .corner(.topRight)
    settings.select(zone: zone)
}

@MainActor
func snapshot(to dir: String) {
    func save(_ view: NSView, _ name: String) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    final class Backdrop: NSView {
        var color = NSColor.white
        override func draw(_ r: NSRect) { color.setFill(); bounds.fill() }
    }
    func edge(_ side: Side, _ glow: Glow, _ a: Assignment, _ frame: NSRect) -> EdgeView {
        let v = EdgeView(frame: frame)
        v.side = side; v.symbol = a.symbol; v.label = a.title; v.color = Palette.color(for: a); v.glow = glow
        return v
    }
    let size = NSRect(x: 0, y: 0, width: 1200, height: 760)
    for (name, color) in [("dark", NSColor(white: 0.12, alpha: 1)), ("white", NSColor.white)] {
        let back = Backdrop(frame: size)
        back.color = color
        back.addSubview(edge(.left, .level(0.38), Assignment(id: "brightness"), NSRect(x: 0, y: 0, width: 290, height: 760)))
        back.addSubview(edge(.right, .level(0.7), Assignment(id: "volume"), NSRect(x: 910, y: 0, width: 290, height: 760)))
        back.addSubview(edge(.bottom, .step(position: 0.5, forward: true), .step(.frames), NSRect(x: 0, y: 0, width: 1200, height: 190)))
        back.addSubview(edge(.top, .tap, Assignment(id: "pause"), NSRect(x: 0, y: 570, width: 1200, height: 190)))
        let flash = CornerView(frame: NSRect(x: 0, y: 460, width: 420, height: 300))
        flash.action = Assignment(id: "pause"); flash.label = flash.action.title; flash.progress = 0.4
        back.addSubview(flash)
        save(back, "light-\(name)")
        back.subviews.forEach { $0.removeFromSuperview() }
        for (c, x, y) in [(Corner.topRight, CGFloat(580), CGFloat(300)), (.bottomLeft, 0, 0)] {
            let fan = FanView(frame: NSRect(x: x, y: y, width: 620, height: 460))
            fan.art.corner = c
            fan.art.items = Setup.factoryFan(.hold(c))?.items ?? []
            fan.art.pick = 1
            back.addSubview(fan)
        }
        save(back, "fan-\(name)")
    }
    let settings = SettingsWindow()
    showcase(settings)
    let content = settings.window.contentView!
    let back = Backdrop(frame: content.bounds)
    back.color = settings.window.backgroundColor
    back.appearance = NSAppearance(named: .darkAqua)
    settings.window.contentView = back
    content.frame = back.bounds
    back.addSubview(content)
    func shoot(_ zone: Zone, _ name: String) {
        settings.select(settings.pad.mode)
        settings.select(zone: zone)
        settings.pad.finishAnimation()
        save(back, name)
    }
    shoot(.corner(.topRight), "window-corner")
    settings.pad.fingers = [Touch(id: 1, state: 4, x: 0.97, y: 0.6)]
    shoot(.edge(.right), "window-edge")
    settings.pad.fingers = []
    Store.shared.edit { s in   // double taps, with and without the other gestures of the corner
        s.set(Assignment(id: "spotlight"), for: .doubleTL, in: Setup.defaultID)
        s.set(Assignment(id: "theme"), for: .doubleBR, in: Setup.defaultID)
        s.set(Assignment.none, for: .holdBL, in: Setup.defaultID)
        s.set(Assignment(id: "url", text: "https://example.com"), for: .doubleBL, in: Setup.defaultID)
        for side in Side.allCases {
            s.set(.chain([Assignment(id: "pause"), Assignment(id: "lock")]), for: .mid(side), in: Setup.defaultID)
        }
    }
    shoot(.edge(.top), "window-pair")
    Store.shared.edit { $0.add(Setup.resolveProfile(id: Setup.resolveID)) }
    settings.select(Setup.resolveID)
    shoot(.corner(.bottomLeft), "window-mode")
    let options = settings.optionsView()
    let box = Backdrop(frame: NSRect(origin: .zero, size: options.fittingSize))
    box.color = NSColor(white: 0.16, alpha: 1)
    box.appearance = NSAppearance(named: .darkAqua)
    options.frame = box.bounds
    box.addSubview(options)
    save(box, "options")
}

@MainActor
func selftest() -> Int32 {
    UserDefaults.standard.removePersistentDomain(forName: Store.testSuite)
    defer { UserDefaults.standard.removePersistentDomain(forName: Store.testSuite) }
    var failures = 0, pressed = 0
    func expect(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("✖ \(what)") } }
    let settings = SettingsWindow()
    Store.shared.edit { $0.add(Setup.resolveProfile(id: Setup.resolveID)) }

    func pressAll(_ name: String, _ menu: () -> NSMenu) {
        for title in menu().items.map(\.title) {
            let now = menu()
            guard let i = now.items.firstIndex(where: { $0.title == title }), now.items[i] is ClosureItem,
                  !title.hasSuffix("…") else { continue }
            now.performActionForItem(at: i)
            pressed += 1
            expect(menu().items.first { $0.title == title }?.state == .on, "\(name): «\(title)»")
        }
    }
    for mode in [Setup.defaultID, Setup.resolveID] {
        settings.select(mode)
        for c in Corner.allCases {
            settings.select(zone: .corner(c))
            pressAll("\(mode) tap \(c)") { settings.tapMenu(.tap(c), nil) }
            pressAll("\(mode) double tap \(c)") { settings.tapMenu(.double(c), nil) }
            settings.setHold(.hold(c), kind: 2)
            expect(settings.current(.hold(c)).id == "none", "\(c): нічого")
            settings.setHold(.hold(c), kind: 1)
            expect(!["none", "fan"].contains(settings.current(.hold(c)).id), "\(c): одна дія")
            settings.setHold(.hold(c), kind: 0)
            let n = settings.current(.hold(c)).items?.count ?? 0
            expect(n >= 2, "\(c): віяло")
            settings.addToFan(.hold(c), Assignment(id: "lock"))
            expect(settings.current(.hold(c)).items?.count == n + 1, "\(c): додати у віяло")
            let menu = settings.fanMenu(.hold(c), n, nil)
            menu.performActionForItem(at: menu.items.firstIndex { $0.title == L("Прибрати", "Remove") }!)
            expect(settings.current(.hold(c)).items?.count == n, "\(c): прибрати з віяла")
        }
        for s in Side.allCases {
            settings.select(zone: .edge(s))
            settings.setEdge(s, kind: 2)
            settings.setEdge(s, kind: 0)
            pressAll("\(mode) edge \(s)") { settings.slideMenu(.edge(s)) }
            settings.setEdge(s, kind: 2)
            settings.setEdge(s, kind: 1)
            settings.setPair(.edge(s), 0, Assignment(id: "app", path: "/Applications/Safari.app"))
            settings.setPair(.edge(s), 1, Assignment(id: "pause"))
            let a = settings.current(.edge(s))
            expect(a.id == "pair" && a.items?[0].id == "app" && a.items?[1].id == "pause", "\(s): програма і пауза на свайп")
            pressAll("\(mode) mid \(s)") { settings.tapMenu(.mid(s), nil) }
            settings.set(.chain([Assignment(id: "pause")]), .mid(s))
            let chain = settings.tapMenu(.mid(s), nil)
            let add = chain.items.first { $0.title == L("Додати крок", "Add a step") }?.submenu
            if let add = add, let i = add.items.firstIndex(where: { $0.title == Assignment(id: "lock").title }) {
                add.performActionForItem(at: i)
            }
            let c = settings.current(.mid(s))
            expect(c.id == "chain" && c.items?.map(\.id) == ["pause", "lock"], "\(s): ланцюжок із двох кроків")
            settings.set(Assignment.none, .mid(s))
        }
    }

    expect(!ActionsFolder.run("/usr/bin/true", environment: [:]), "дія поза текою дій не запускається")

    // Steps that type text one after another must give back what the user had copied.
    let board = NSPasteboard(name: .init("com.slava.dotork.selftest"))
    let realPress = Typing.press
    var typed: [String] = []
    Typing.board = board
    Typing.press = { code, _ in
        if code == 9 { typed.append(board.string(forType: .string) ?? "") }
        if code == 8 { board.clearContents(); board.setString("виділене", forType: .string) }
    }
    func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func copy(_ text: String) { board.clearContents(); board.setString(text, forType: .string) }
    copy("моє")
    Typing.paste("раз"); wait(0.3); Typing.paste("два"); wait(0.3); Typing.paste("три"); wait(0.8)
    expect(typed == ["раз", "два", "три"], "ланцюжок вставив \(typed)")
    expect(board.string(forType: .string) == "моє", "після ланцюжка в буфері «\(board.string(forType: .string) ?? "")»")
    var selected: String?
    Typing.paste("раз"); wait(0.3); Typing.selection { selected = $0 }; wait(0.8)
    expect(selected == "виділене" && board.string(forType: .string) == "моє", "текст і пошук: у буфері «\(board.string(forType: .string) ?? "")»")
    Typing.paste("раз"); wait(0.2); copy("нове"); wait(0.6)
    expect(board.string(forType: .string) == "нове", "щойно скопійоване затерто")
    Typing.board = .general
    Typing.press = realPress
    board.releaseGlobally()

    settings.setRehearsal(true)
    expect(Store.shared.rehearsal, "перевірка вмикається")
    settings.setRehearsal(false)
    expect(!Store.shared.rehearsal, "перевірка вимикається")

    // A shortcut recorded right in the row.
    settings.select(Setup.defaultID)
    settings.select(zone: .corner(.topLeft))
    settings.record(in: nil) { settings.set($0, .tapTL) }
    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
                               windowNumber: 0, context: nil, characters: "z", charactersIgnoringModifiers: "z",
                               isARepeat: false, keyCode: 6)!
    NSApp.postEvent(key, atStart: false)
    if let e = NSApp.nextEvent(matching: .keyDown, until: Date().addingTimeInterval(1), inMode: .default, dequeue: true) {
        NSApp.sendEvent(e)
    }
    expect(settings.current(.tapTL).title == "⇧⌘Z", "запис клавіш дав «\(settings.current(.tapTL).title)»")

    // Closing the window must take Dotork out of the Dock but leave it running.
    settings.show()
    // The empty toolbar must not lie on top of the mode buttons.
    if let frame = settings.window.contentView?.superview {
        frame.layoutSubtreeIfNeeded()
        let hit = frame.hitTest(NSPoint(x: 130, y: settings.window.frame.height - 26))
        expect(hit is Pill, "кнопка режиму не ловить клацання: \(hit.map { "\(type(of: $0))" } ?? "нічого")")
    }
    expect(NSApp.activationPolicy() == .regular, "з відкритим вікном нема значка в Dock")
    settings.window.close()
    expect(NSApp.activationPolicy() == .accessory, "після закриття значок лишився серед запущених")
    print("Пунктів меню натиснуто: \(pressed), помилок: \(failures)")
    return failures == 0 ? 0 : 1
}
