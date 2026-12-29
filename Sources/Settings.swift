// Settings window: modes on top, the live trackpad on the left, the chosen corner or edge on the right.
import Cocoa
import ServiceManagement

final class SettingsWindow: NSObject, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1072, height: 652),
                          styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
    let pad = PadView(frame: NSRect(x: 24, y: 92, width: 690, height: 500))
    private let modes = NSStackView(), panel = NSStackView(), footer = NSStackView()
    private let popover = NSPopover()
    private var monitor: Any?
    private var seen = false
    var update: (version: String, install: () -> Void)? { didSet { refresh() } }
    var checkUpdates: (() -> Void)?
    var onChange: (() -> Void)?

    override init() {
        super.init()
        window.title = "Dotork"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.toolbar = NSToolbar()            // empty: it only gives the close button the height of our top row
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Palette.window
        let root = window.contentView!
        root.addSubview(pad)
        pad.onSelect = { [weak self] z in self?.select(zone: z) }

        modes.spacing = 4
        let gear = Pill("") { [weak self] in self?.toggleOptions() }
        gear.symbol = "gearshape.fill"
        gear.setAccessibilityLabel(L("Налаштування", "Settings"))
        gear.toolTip = L("Налаштування", "Settings")
        gearButton = gear
        rehearsalPill.symbol = "hand.tap.fill"
        rehearsalPill.toolTip = L("Жести лише показують, що зробили б. Вимикається, коли закриваєш вікно.",
                                  "Gestures only show what they would do. Turns off when you close the window.")
        rehearsalPill.onPress = { [weak self] in self?.setRehearsal(!Store.shared.rehearsal) }
        panel.orientation = .vertical
        panel.alignment = .leading
        panel.spacing = 8
        footer.spacing = 12
        for v in [modes, rehearsalPill, gear, panel, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            modes.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 88),
            modes.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            modes.heightAnchor.constraint(equalToConstant: 32),
            modes.trailingAnchor.constraint(lessThanOrEqualTo: rehearsalPill.leadingAnchor, constant: -12),
            rehearsalPill.trailingAnchor.constraint(equalTo: gear.leadingAnchor, constant: -8),
            rehearsalPill.centerYAnchor.constraint(equalTo: modes.centerYAnchor),
            gear.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            gear.centerYAnchor.constraint(equalTo: modes.centerYAnchor),
            panel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 742),
            panel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            panel.topAnchor.constraint(equalTo: root.topAnchor, constant: 64),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            footer.heightAnchor.constraint(equalToConstant: 32)])
        select(Setup.defaultID)
        refresh()
    }
    private weak var gearButton: NSView?
    private let rehearsalPill = Pill(L("Перевірити", "Try out"))

    /// Trying gestures out without running them.
    func setRehearsal(_ on: Bool) {
        Store.shared.rehearsal = on
        rehearsalPill.selected = on
        rehearsalPill.prominent = on
        rehearsalPill.needsDisplay = true
    }

    // MARK: State

    /// The line under the trackpad: an update, a missing permission or the state of the trackpad.
    private var footerState = ""
    func refresh() {
        let access = Store.isThrowaway ? .allApps : AppControl.access
        let state = update.map { "u" + $0.version } ?? (access == .none ? "access" : access == .chosenApps ? "chosen" : seen ? "live" : "wait")
        guard state != footerState else { return }
        footerState = state
        footer.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func add(_ text: String, _ alpha: CGFloat) { footer.addArrangedSubview(makeLabel(text, 12.5, .medium, alpha)) }
        if let u = update {
            add(L("Вийшов Dotork \(u.version)", "Dotork \(u.version) is out"), 0.9)
            let b = Pill(L("Оновити", "Update"), u.install)
            b.prominent = true
            footer.addArrangedSubview(b)
        } else if access != .allApps {
            add(access == .none
                ? L("Краї вже працюють. Для кутів і клавіш потрібен дозвіл macOS.", "Edges already work. Corners and shortcuts need a macOS permission.")
                : L("Dotork натискає клавіші лише у вибраних програмах.", "Dotork can press keys only in the apps you chose."), 0.9)
            let b = Pill(access == .none ? L("Дозволити", "Allow") : L("Дозволити всюди", "Allow Everywhere")) { [weak self] in
                self?.openAccessibility(again: access == .chosenApps)
            }
            b.prominent = true
            footer.addArrangedSubview(b)
        } else {
            add(seen ? L("Вікно можна закрити: жести працюватимуть далі.", "You can close this window: gestures keep working.")
                     : L("Торкнися трекпада, і палець з’явиться на схемі.", "Touch the trackpad and your finger appears here."), 0.6)
        }
        footer.addArrangedSubview(NSView())
    }

    /// Called for every movement of a finger: ask macOS about the permission at most once a second.
    private var refreshed = 0.0
    func touched() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !seen || now - refreshed > 1 else { return }
        refreshed = now
        seen = true
        refresh()
    }

    func show(mode: String? = nil) {
        refresh()
        if let m = mode { select(m) }
        if !window.isVisible { window.center() }
        NSApp.setActivationPolicy(.regular)     // in the Dock while the window is open
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        pad.unfold()
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
        setRehearsal(false)
        NSApp.setActivationPolicy(.accessory)
    }

    func select(_ id: String) {
        pad.mode = Store.shared.setup.profile(id) == nil ? Setup.defaultID : id
        modes.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for p in Store.shared.setup.profiles {
            let b = Pill(p.title) { [weak self] in self?.select(p.id) }
            b.selected = p.id == pad.mode
            if p.id == Setup.defaultID { b.symbol = "hand.point.up.left.fill" }
            else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.id) {
                b.icon = NSWorkspace.shared.icon(forFile: url.path)
            }
            modes.addArrangedSubview(b)
        }
        let add = Pill(L("Додати програму", "Add an app")) { [weak self] in self?.addMode() }
        add.symbol = "plus"
        add.toolTip = L("Окремі жести для однієї програми", "Separate gestures for one app")
        modes.addArrangedSubview(add)
        rebuild()
    }

    func select(zone: Zone) {
        stopRecording()
        pad.selected = zone
        rebuild()
    }

    private func save(_ change: (inout Setup) -> Void) {
        Store.shared.edit(change)
        select(pad.mode)
        onChange?()
    }

    func set(_ a: Assignment?, _ slot: Slot) { save { $0.set(a, for: slot, in: pad.mode) } }
    func current(_ slot: Slot) -> Assignment { Store.shared.setup.resolve(slot, in: pad.mode) }
    private func inherited(_ slot: Slot) -> Bool {
        pad.mode != Setup.defaultID && !Store.shared.setup.isOwn(slot, in: pad.mode)
    }

    // MARK: The panel on the right

    private func put(_ v: NSView, after space: CGFloat? = nil) {
        panel.addArrangedSubview(v)
        v.widthAnchor.constraint(equalTo: panel.widthAnchor).isActive = true
        if let space = space { panel.setCustomSpacing(space, after: v) }
    }

    private func row(_ a: Assignment, caption: String? = nil, inherited: Bool = false, _ menu: @escaping (ActionRow) -> NSMenu) -> ActionRow {
        let r = ActionRow(a.title)
        r.caption = caption
        r.current = a
        r.inherited = inherited
        r.makeMenu = { [weak r] in r.map(menu) ?? NSMenu() }
        r.setAccessibilityLabel([caption, a.title].compactMap { $0 }.joined(separator: ": "))
        return r
    }

    private func rebuild() {
        panel.arrangedSubviews.forEach { $0.removeFromSuperview() }
        put(makeLabel(pad.selected.title, 20, .semibold, 1), after: 16)
        switch pad.selected {
        case .corner(let c): buildCorner(c)
        case .edge(let s): buildEdge(s)
        }
        if pad.mode != Setup.defaultID {
            let name = Store.shared.setup.profile(pad.mode)?.title ?? ""
            put(makeLabel(L("Тьмяне взято зі «Звичайного». Режим вмикається сам, коли відкрито \(name).",
                            "Faded choices come from Default. This mode turns on when \(name) is in front."), 12, .regular, 0.6))
            let remove = Pill(L("Прибрати режим", "Remove mode")) { [weak self] in self?.removeMode() }
            remove.symbol = "trash"
            panel.addArrangedSubview(remove)
        }
    }

    private func buildCorner(_ c: Corner) {
        let tap = Slot.tap(c), hold = Slot.hold(c)
        put(row(current(tap), caption: L("Короткий тап", "Quick tap"), inherited: inherited(tap)) { [weak self] r in
            self!.tapMenu(tap, r)
        }, after: 6)
        let double = Slot.double(c)
        put(row(current(double), caption: L("Подвійний тап", "Double tap"), inherited: inherited(double)) { [weak self] r in
            self!.tapMenu(double, r)
        }, after: 18)

        let a = current(hold)
        put(makeLabel(L("Утримати або натиснути", "Hold or press"), 12.5, .medium, 0.65), after: 6)
        put(Segments([L("Віяло", "Fan"), L("Одна дія", "One action"), L("Нічого", "Nothing")],
                     selected: a.id == "fan" ? 0 : a.id == "none" ? 2 : 1) { [weak self] i in self?.setHold(hold, kind: i) })
        if a.id == "fan", let items = a.items {
            for (i, item) in items.enumerated() {
                put(row(item, inherited: inherited(hold)) { [weak self] r in self!.fanMenu(hold, i, r) })
            }
            if items.count < Assignment.maxFan {
                let add = Pill(L("Додати дію", "Add an action")) {}
                add.symbol = "plus"
                add.onPress = { [weak self, weak add] in
                    guard let self = self, let add = add else { return }
                    self.actionMenu(current: nil, row: nil) { self.addToFan(hold, $0) }
                        .popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: add)
                }
                panel.addArrangedSubview(add)
            }
        } else if a.id != "none" {
            put(row(a, inherited: inherited(hold)) { [weak self] r in self!.tapMenu(hold, r) })
        }
        panel.setCustomSpacing(16, after: panel.arrangedSubviews.last!)
    }

    private func buildEdge(_ s: Side) {
        let slot = Slot.edge(s), a = current(slot)
        put(makeLabel(L("Свайп уздовж краю", "Swipe along the edge"), 12.5, .medium, 0.65), after: 6)
        put(Segments([L("Плавно", "Smooth"), L("Дві дії", "Two actions"), L("Нічого", "Nothing")],
                     selected: a.id == "none" ? 2 : a.id == "pair" ? 1 : 0) { [weak self] i in self?.setEdge(s, kind: i) }, after: 12)
        if a.id == "pair", let items = a.items, items.count == 2 {
            for i in 0..<2 {
                let d = s.directions[i]
                put(row(items[i], caption: "\(d.arrow)  \(d.name)", inherited: inherited(slot)) { [weak self] r in
                    self!.actionMenu(current: items[i], row: r) { self?.setPair(slot, i, $0) }
                })
            }
            if items.contains(where: { $0.id == "key" }) {
                put(Switch(L("Повторювати, поки веду палець", "Repeat while I keep moving"), a.repeats == true) { [weak self] on in
                    self?.set(.pair(items[0], items[1], repeats: on), slot)
                })
            }
            put(makeLabel(L("Один свайп виконує одну дію. Можна поставити програму, знімок, паузу чи свої клавіші.",
                            "One swipe runs one action: an app, a capture, pause or your own shortcut."), 12, .regular, 0.6), after: 16)
        } else if a.id != "none" {
            put(row(a, inherited: inherited(slot)) { [weak self] _ in self!.slideMenu(slot) })
            put(makeLabel(a.id == "step"
                ? L("Клавіші натискаються крок за кроком, поки ведеш палець.", "Keys are pressed step by step as you move.")
                : L("Рівень змінюється разом із пальцем.", "The level follows your finger."), 12, .regular, 0.6), after: 16)
        }
        let mid = Slot.mid(s)
        put(row(current(mid), caption: L("Тап посередині краю", "Tap in the middle of the edge"), inherited: inherited(mid)) { [weak self] r in
            self!.tapMenu(mid, r)
        }, after: 6)
        put(makeLabel(L("Працює, лише коли тут щось вибрано. Кути й свайпи не заважають.",
                        "Works only when something is chosen here. Corners and swipes are not affected."), 12, .regular, 0.6), after: 16)
    }

    // MARK: Changes

    func setHold(_ slot: Slot, kind: Int) {
        let a = current(slot)
        switch kind {
        case 0: if a.id != "fan" { set(Setup.factoryFan(slot), slot) }
        case 1: if a.id == "fan" || a.id == "none" { set(a.items?.first ?? Assignment(id: "pause"), slot) }
        default: set(Assignment.none, slot)
        }
    }

    func setEdge(_ s: Side, kind: Int) {
        let slot = Slot.edge(s), a = current(slot)
        switch kind {
        case 0: if a.id == "pair" || a.id == "none" { set(Assignment(id: s == .left ? "brightness" : "volume"), slot) }
        case 1:
            guard a.id != "pair" else { return }
            // Keys chosen for a smooth swipe stay: they become the two actions.
            if a.id == "step", a.keys.count == 2 {
                set(.pair(Assignment(id: "key", keys: [a.keys[0]]), Assignment(id: "key", keys: [a.keys[1]]), repeats: true), slot)
            } else { set(.pair(.none, .none), slot) }
        default: set(Assignment.none, slot)
        }
    }

    func setPair(_ slot: Slot, _ i: Int, _ a: Assignment) {
        guard var items = current(slot).items, items.count == 2 else { return }
        items[i] = a
        set(.pair(items[0], items[1], repeats: current(slot).repeats == true), slot)
    }

    func setFan(_ slot: Slot, _ items: [Assignment]) {
        set(items.isEmpty ? Assignment.none : .fan(items, current(slot).name), slot)
    }
    func addToFan(_ slot: Slot, _ a: Assignment) { setFan(slot, (current(slot).items ?? []) + [a]) }

    // MARK: Menus

    func actionMenu(current: Assignment?, row: ActionRow?, _ apply: @escaping (Assignment) -> Void) -> NSMenu {
        let menu = NSMenu()
        for g in Assignment.tapGroups {
            if let app = g.app, NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) == nil { continue }
            menu.addItem(.sectionHeader(title: g.title))
            for id in g.ids {
                let a = Assignment(id: id)
                menu.addItem(ClosureItem(a.title, checked: current?.id == id,
                                         icon: NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil)) { apply(a) })
            }
        }
        menu.addItem(.sectionHeader(title: L("Своє", "Your own")))
        menu.addItem(ClosureItem(L("Відкрити програму…", "Open an app…"), checked: current?.id == "app",
                                 icon: NSImage(systemSymbolName: "app.badge", accessibilityDescription: nil)) { [weak self] in
            self?.chooseApp { apply(Assignment(id: "app", path: $0.path)) }
        })
        menu.addItem(ClosureItem(L("Натиснути клавіші…", "Press a shortcut…"), checked: current?.id == "key",
                                 icon: NSImage(systemSymbolName: "command", accessibilityDescription: nil)) { [weak self] in
            self?.record(in: row, apply)
        })
        menu.addItem(ClosureItem(L("Відкрити файл чи теку…", "Open a file or folder…"), checked: current?.id == "file",
                                 icon: NSImage(systemSymbolName: "doc.fill", accessibilityDescription: nil)) { [weak self] in
            self?.chooseFile { apply(Assignment(id: "file", path: $0.path)) }
        })
        menu.addItem(.sectionHeader(title: L("Моя тека дій", "My actions folder")))
        for url in ActionsFolder.list() {
            let a = Assignment(id: "action", path: url.path)
            menu.addItem(ClosureItem(a.title, checked: current?.id == "action" && current?.path == url.path,
                                     icon: NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil)) { apply(a) })
        }
        menu.addItem(ClosureItem(L("Відкрити теку дій…", "Open the actions folder…"),
                                 icon: NSImage(systemSymbolName: "folder", accessibilityDescription: nil)) { ActionsFolder.reveal() })
        menu.addItem(.sectionHeader(title: L("Команди й посилання", "Commands and links")))
        for id in Assignment.textIDs {
            let words = Self.textPrompts[id]!
            menu.addItem(ClosureItem(words.menu, checked: current?.id == id,
                                     icon: NSImage(systemSymbolName: Assignment(id: id).symbol, accessibilityDescription: nil)) { [weak self] in
                let old = current?.id == id ? current : nil
                self?.askText(words.title, words.hint, words.placeholder, old?.text ?? "", name: old?.name) { text, name in
                    apply(Assignment(id: id, name: name, text: text))
                }
            })
        }
        return menu
    }

    private func addReset(_ menu: NSMenu, _ slot: Slot) {
        guard pad.mode != Setup.defaultID else { return }
        menu.insertItem(ClosureItem(L("Як у «Звичайному»", "Same as Default"), checked: inherited(slot)) { [weak self] in self?.set(nil, slot) }, at: 0)
        menu.insertItem(.separator(), at: 1)
    }

    func tapMenu(_ slot: Slot, _ row: ActionRow?) -> NSMenu {
        let now = current(slot)
        let menu = actionMenu(current: now, row: row) { [weak self] in self?.set($0, slot) }
        if now.id == "chain" || now.id == "toggle" { addChainSteps(menu, slot) }
        addReset(menu, slot)
        menu.addItem(.separator())
        if now.id != "toggle" {
            menu.addItem(ClosureItem(L("Перемикач: раз одне, раз інше…", "Toggle: one, then the other…"),
                                     icon: NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)) { [weak self] in
                let start = now.id == "chain" ? Array((now.items ?? []).prefix(2)) : (now.id == "none" ? [] : [now])
                self?.set(.toggle(start), slot)
                self?.notice(L("Дві дії додаються в меню цього рядка: перша на один тап, друга на наступний.",
                               "Add the two actions from this row's menu: the first on one tap, the second on the next."))
            })
        }
        if now.id != "chain" {
            menu.addItem(ClosureItem(L("Ланцюжок дій…", "Chain of actions…"),
                                     icon: NSImage(systemSymbolName: "list.number", accessibilityDescription: nil)) { [weak self] in
                self?.set(.chain(now.id == "toggle" ? now.items ?? [] : (now.id == "none" ? [] : [now])), slot)
                self?.notice(L("Кроки додаються в меню цього рядка, до \(Assignment.maxChain).",
                               "Add steps from this row's menu, up to \(Assignment.maxChain)."))
            })
        }
        menu.addItem(ClosureItem(Assignment.none.title, checked: now.id == "none") { [weak self] in self?.set(Assignment.none, slot) })
        return menu
    }

    /// A chain or a toggle is edited in its own row's menu, so the panel stays the same size.
    private func addChainSteps(_ menu: NSMenu, _ slot: Slot) {
        let now = current(slot), isToggle = now.id == "toggle"
        let steps = now.items ?? []
        let limit = isToggle ? 2 : Assignment.maxChain
        func setSteps(_ changed: [Assignment]) { set(Assignment(id: now.id, name: now.name, items: changed), slot) }
        var at = 0
        func insert(_ item: NSMenuItem) { menu.insertItem(item, at: at); at += 1 }
        insert(.sectionHeader(title: isToggle ? L("Тапи по черзі", "Taps in turn") : L("Кроки, по черзі", "Steps, in order")))
        for (i, step) in steps.enumerated() {
            let item = NSMenuItem(title: "\(i + 1). \(step.title)", action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: step.symbol, accessibilityDescription: nil)
            let sub = actionMenu(current: step, row: nil) { a in
                var changed = steps
                changed[i] = a
                setSteps(changed)
            }
            sub.addItem(.separator())
            if i > 0 {
                sub.addItem(ClosureItem(L("Раніше", "Earlier")) {
                    var changed = steps
                    changed.swapAt(i, i - 1)
                    setSteps(changed)
                })
            }
            sub.addItem(ClosureItem(L("Прибрати крок", "Remove step")) {
                var changed = steps
                changed.remove(at: i)
                setSteps(changed)
            })
            item.submenu = sub
            insert(item)
        }
        if steps.count < limit {
            let add = NSMenuItem(title: isToggle ? (steps.isEmpty ? L("Перший тап", "First tap") : L("Другий тап", "Second tap"))
                                                 : L("Додати крок", "Add a step"), action: nil, keyEquivalent: "")
            add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
            add.submenu = actionMenu(current: nil, row: nil) { setSteps(steps + [$0]) }
            insert(add)
        }
        insert(.separator())
        insert(.sectionHeader(title: isToggle ? L("Замість перемикача", "Instead of the toggle") : L("Замість ланцюжка", "Instead of the chain")))
    }

    private func notice(_ text: String) { put(makeLabel(text, 12, .regular, 0.75), after: 12) }

    func slideMenu(_ slot: Slot) -> NSMenu {
        let menu = NSMenu(), now = current(slot)
        for id in Assignment.slideChoices {
            let a = Assignment(id: id)
            menu.addItem(ClosureItem(a.title, checked: now.id == id,
                                     icon: NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil)) { [weak self] in self?.set(a, slot) })
        }
        menu.addItem(.sectionHeader(title: L("Крок за кроком, клавішами", "Step by step, with keys")))
        for preset in Assignment.StepPreset.allCases {
            let a = Assignment.step(preset)
            menu.addItem(ClosureItem("\(a.title)   \(a.keys.map(\.label).joined(separator: "  "))", checked: now == a) { [weak self] in self?.set(a, slot) })
        }
        addReset(menu, slot)
        return menu
    }

    func fanMenu(_ slot: Slot, _ i: Int, _ row: ActionRow?) -> NSMenu {
        let items = current(slot).items ?? []
        let menu = actionMenu(current: items[i], row: row) { [weak self] a in
            var changed = items
            changed[i] = a
            self?.setFan(slot, changed)
        }
        addReset(menu, slot)
        menu.addItem(.separator())
        if i > 0 {
            menu.addItem(ClosureItem(L("Підняти вище", "Move up")) { [weak self] in
                var changed = items
                changed.swapAt(i, i - 1)
                self?.setFan(slot, changed)
            })
        }
        menu.addItem(ClosureItem(L("Прибрати", "Remove")) { [weak self] in
            var changed = items
            changed.remove(at: i)
            self?.setFan(slot, changed)
        })
        return menu
    }

    /// The row itself waits for the keys; no extra window.
    func record(in row: ActionRow?, _ apply: @escaping (Assignment) -> Void) {
        stopRecording()
        let target = row ?? {
            let r = ActionRow("")
            put(r)
            return r
        }()
        target.recording = true
        recordingRow = target
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] e in
            if e.type == .leftMouseDown { self?.select(self!.pad.mode); self?.stopRecording(); return e }
            let mask = Shortcut.shift | Shortcut.control | Shortcut.option | Shortcut.command
            let flags = UInt64(e.modifierFlags.rawValue) & mask
            self?.stopRecording()
            if e.keyCode == 53 && flags == 0 { self?.rebuild() }
            else { apply(Assignment(id: "key", keys: [Shortcut(code: Int(e.keyCode), flags: flags)])) }
            return nil
        }
    }
    private weak var recordingRow: ActionRow?

    private func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        recordingRow?.recording = false
    }

    // MARK: Your own actions

    private static let textPrompts: [String: (menu: String, title: String, hint: String, placeholder: String)] = [
        "shortcut": (L("Запустити швидку команду…", "Run a shortcut…"), L("Швидка команда", "Shortcut"),
                     L("Назва так, як у програмі «Швидкі команди».", "The name exactly as in the Shortcuts app."),
                     L("Наприклад: Нотатка дня", "For example: Daily note")),
        "url": (L("Відкрити посилання…", "Open a link…"), L("Посилання", "Link"),
                L("Сайт, mailto: чи посилання на програму, як-от obsidian://.", "A website, mailto: or an app link such as obsidian://."),
                "https://"),
        "script": (L("Виконати команду…", "Run a command…"), L("Команда терміналу", "Terminal command"),
                   L("Виконується у zsh від твого імені, без вікна. Став лише ту, якій довіряєш.",
                     "Runs in zsh as you, without a window. Only use one you trust."),
                   "open -a Music"),
        "text": (L("Вставити свій текст…", "Type your own text…"), L("Текст", "Text"),
                 L("Вставляється там, де курсор. Буфер обміну потім повертається як був.",
                   "Typed where the cursor is. The clipboard is put back afterwards."),
                 L("Наприклад: З повагою, Слава", "For example: Best regards")),
        "webhook": (L("Надіслати вебхук…", "Send a webhook…"), L("Вебхук", "Webhook"),
                    L("Dotork надішле POST з назвою режиму й жесту, наприклад у Home Assistant чи n8n.",
                      "Dotork sends a POST with the mode and gesture, for example to Home Assistant or n8n."),
                    "https://")]

    /// One line of text and an optional short name for the light and the menu.
    private func askText(_ title: String, _ hint: String, _ placeholder: String, _ value: String, name: String?,
                         _ done: @escaping (String, String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = hint
        let field = NSTextField(string: value)
        field.placeholderString = placeholder
        let label = NSTextField(string: name ?? "")
        label.placeholderString = L("Підпис (можна не писати)", "Label (optional)")
        let stack = NSStackView(views: [field, label])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: 56)
        for f in [field, label] { f.widthAnchor.constraint(equalToConstant: 320).isActive = true }
        alert.accessoryView = stack
        alert.addButton(withTitle: L("Зберегти", "Save"))
        alert.addButton(withTitle: L("Скасувати", "Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let caption = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !text.isEmpty else { return }
            done(text, caption.isEmpty ? nil : caption)
        }
    }

    private func chooseFile(_ done: @escaping (URL) -> Void) {
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.prompt = L("Обрати", "Choose")
        open.beginSheetModal(for: window) { if $0 == .OK, let url = open.url { done(url) } }
    }

    // MARK: Apps

    private func chooseApp(_ done: @escaping (URL) -> Void) {
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.prompt = L("Обрати", "Choose")
        open.beginSheetModal(for: window) { if $0 == .OK, let url = open.url { done(url) } }
    }

    private func addMode() {
        chooseApp { [weak self] url in
            guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            self?.save { $0.add(Setup.newProfile(id: id, name: name)) }
            self?.select(id)
        }
    }

    private func removeMode() {
        guard let p = Store.shared.setup.profile(pad.mode), p.id != Setup.defaultID else { return }
        let alert = NSAlert()
        alert.messageText = L("Прибрати режим «\(p.title)»?", "Remove the \(p.title) mode?")
        alert.informativeText = L("Його жести зникнуть. Сама програма лишиться.", "Its gestures will be gone. The app itself stays.")
        alert.addButton(withTitle: L("Прибрати", "Remove"))
        alert.addButton(withTitle: L("Скасувати", "Cancel"))
        alert.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn else { return }
            self?.pad.mode = Setup.defaultID
            self?.save { $0.remove(p.id) }
        }
    }

    // MARK: Options behind the gear

    private func toggleOptions() {
        if popover.isShown { popover.close(); return }
        guard let gear = gearButton else { return }
        popover.contentViewController = NSViewController()
        popover.contentViewController?.view = optionsView()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.show(relativeTo: gear.bounds, of: gear, preferredEdge: .minY)
    }

    func optionsView() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        func add(_ v: NSView, _ space: CGFloat? = nil) {
            stack.addArrangedSubview(v)
            v.widthAnchor.constraint(equalToConstant: 284).isActive = true
            if let s = space { stack.setCustomSpacing(s, after: v) }
        }
        add(Switch(L("Жести ввімкнено", "Gestures on"), Store.shared.enabled) { [weak self] in Store.shared.enabled = $0; self?.onChange?() })
        add(Switch(L("Натиск у куті відкриває віяло", "Pressing a corner opens its fan"), Store.shared.fanOnPress) { [weak self] in
            Store.shared.fanOnPress = $0
            self?.onChange?()
        })
        add(Switch(L("Тактильне клацання", "Haptic clicks"), Store.shared.haptics) { Store.shared.haptics = $0 })
        let login = Switch(L("Запускати разом із Маком", "Open at login"), SMAppService.mainApp.status == .enabled) { _ in }
        login.onPress = { [weak login] in
            let on = SMAppService.mainApp.status != .enabled
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSAlert(error: error).runModal() }
            login?.set(SMAppService.mainApp.status == .enabled)
        }
        login.action = #selector(FlatButton.firePress)
        add(login, 16)
        add(makeLabel(L("Швидкість свайпів", "Swipe speed"), 13, .medium, 0.9), 4)
        let slider = NSSlider(value: Double(Store.shared.speed), minValue: 0.3, maxValue: 1.8, target: self, action: #selector(speed))
        slider.trackFillColor = Palette.amber
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.setAccessibilityLabel(L("Швидкість свайпів", "Swipe speed"))
        add(slider, 16)
        add(makeLabel(L("Розмір зон", "Zone size"), 13, .medium, 0.9), 4)
        let zones = NSSlider(value: Double(Store.shared.zoneScale), minValue: 0.7, maxValue: 1.5, target: self, action: #selector(zoneSize))
        zones.trackFillColor = Palette.amber
        zones.translatesAutoresizingMaskIntoConstraints = false
        zones.setAccessibilityLabel(L("Розмір зон", "Zone size"))
        add(zones, 16)
        if Store.shared.setup.profiles.count > 1 {
            add(makeLabel(L("Який режим діє", "Active mode"), 13, .medium, 0.9), 6)
            let pinned = NSPopUpButton()
            pinned.translatesAutoresizingMaskIntoConstraints = false
            pinned.target = self
            pinned.action = #selector(pin(_:))
            pinned.addItem(withTitle: L("Сам, за програмою", "Follow the app in front"))
            for p in Store.shared.setup.profiles {
                pinned.addItem(withTitle: L("Завжди ", "Always ") + p.title)
                pinned.lastItem?.representedObject = p.id
                if p.id == Store.shared.setup.pinned { pinned.select(pinned.lastItem) }
            }
            add(pinned, 16)
        }
        let exportPill = Pill(L("Зберегти…", "Save…")) { [weak self] in self?.popover.close(); self?.exportSetup() }
        let importPill = Pill(L("Відкрити…", "Open…")) { [weak self] in self?.popover.close(); self?.importSetup() }
        exportPill.symbol = "square.and.arrow.up"
        importPill.symbol = "square.and.arrow.down"
        let files = NSStackView(views: [exportPill, importPill, NSView()])
        files.spacing = 8
        files.translatesAutoresizingMaskIntoConstraints = false
        add(makeLabel(L("Усі жести й режими у файлі", "All gestures and modes as a file"), 13, .medium, 0.9), 6)
        add(files, 16)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let check = Pill(L("Оновлення", "Updates")) { [weak self] in self?.popover.close(); self?.checkUpdates?() }
        let quit = Pill(L("Вийти з Dotork", "Quit Dotork")) { NSApp.terminate(nil) }
        check.selected = true
        quit.selected = true
        let buttons = NSStackView(views: [check, quit, NSView(), makeLabel(version, 12, .regular, 0.55)])
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false
        add(buttons)
        return stack
    }

    // MARK: Sharing a setup

    private func exportSetup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Dotork.dotork"
        panel.beginSheetModal(for: window) { r in
            guard r == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do { try encoder.encode(Store.shared.setup).write(to: url) }
            catch { NSAlert(error: error).runModal() }
        }
    }

    private func importSetup() {
        let open = NSOpenPanel()
        open.prompt = L("Відкрити", "Open")
        open.beginSheetModal(for: window) { [weak self] r in
            guard let self = self, r == .OK, let url = open.url else { return }
            guard let data = try? Data(contentsOf: url), let setup = try? JSONDecoder().decode(Setup.self, from: data),
                  setup.isUsable else {
                let bad = NSAlert()
                bad.messageText = L("Це не файл налаштувань Dotork", "This is not a Dotork settings file")
                bad.runModal()
                return
            }
            let ask = NSAlert()
            ask.messageText = L("Замінити всі жести й режими?", "Replace all gestures and modes?")
            var info = L("Те, що налаштовано зараз, зникне. Спершу можна зберегти його у файл.",
                         "What is set up now will be gone. You can save it to a file first.")
            if setup.programs > 0 {
                info += "\n\n" + L("Жести з цього файлу запускатимуть програми, файли чи команди: \(setup.programs). Відкривай лише файл від того, кому довіряєш.",
                                    "Gestures from this file will run apps, files or commands: \(setup.programs). Only open a file from someone you trust.")
            }
            ask.informativeText = info
            ask.addButton(withTitle: L("Замінити", "Replace"))
            ask.addButton(withTitle: L("Скасувати", "Cancel"))
            ask.beginSheetModal(for: self.window) { [weak self] answer in
                guard answer == .alertFirstButtonReturn else { return }
                self?.pad.mode = Setup.defaultID
                self?.save { $0 = setup }
            }
        }
    }

    @objc private func speed(_ s: NSSlider) { Store.shared.speed = s.floatValue; onChange?() }
    @objc private func zoneSize(_ s: NSSlider) {
        Store.shared.zoneScale = s.floatValue
        Config.zoneScale = s.floatValue
        pad.needsDisplay = true
        onChange?()
    }

    @objc private func pin(_ b: NSPopUpButton) {
        let id = b.selectedItem?.representedObject as? String
        save { $0.pinned = id }
    }

    private func openAccessibility(again: Bool) {
        guard AppControl.needsGuide else { return AppControl.openSettings() }
        accessGuide(again: again).beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { AppControl.openSettings() } }
    }

    /// Since macOS 27.3 the app is added to the list by hand, past five warnings: say what to press there.
    func accessGuide(again: Bool) -> NSAlert {
        let name = AppControl.settingName
        let first = again
            ? L("Вибери Dotork у списку, прибери його кнопкою «−» і додай знову кнопкою «+».", "Select Dotork in the list, remove it with “−” and add it back with “+”.")
            : L("Натисни «+» і вибери Dotork.", "Click “+” and pick Dotork.")
        let guide = NSAlert()
        guide.messageText = L("Дозволь Dotork натискати клавіші", "Let Dotork press keys")
        guide.informativeText = L("Відкриється розділ «\(name.uk)».\n\n1. \(first)\n2. Натисни «Обхід системних захистів», а не «Оберіть програми». Якщо вибрати лише окремі програми, у решті жести не спрацюють.\n3. Підтвердь попередження і введи пароль.\n\nmacOS так попереджає про кожну програму, що керує іншими. Dotork потрібно це, щоб натискати клавіші, клацати й рухати вікна.",
                                  "This opens “\(name.en)”.\n\n1. \(first)\n2. Click Override System Protections, not Choose Apps. If you pick only some apps, gestures will do nothing in the others.\n3. Confirm the warnings and enter your password.\n\nmacOS warns like this about every app that controls others. Dotork needs it to press keys, click and move windows.")
        guide.addButton(withTitle: L("Відкрити параметри", "Open Settings"))
        guide.addButton(withTitle: L("Пізніше", "Later"))
        return guide
    }
}
