import Cocoa
import Combine
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let recognizer = GestureRecognizer()
    private let light = Light()
    private let brightness = Brightness()
    private lazy var settings = SettingsWindow()
    private var cursorLock: CGPoint?
    private var volume: Float = 0
    private var trial: Float = 0               // the level shown while gestures are only tried out
    private var mode = Setup.defaultID         // the mode in effect
    private var frontApp: String?              // last app in front, Dotork itself aside
    private var sliding = Assignment.none      // what the current swipe does
    private var slidingSide = Side.left
    private var stepper = Stepper()
    private var flick = Flick()
    private let updater = Updater(.init(repo: "slavashootit/dotork", bundleID: "com.slava.dotork",
                                        // The certificate our releases are signed with. A fork puts its own here.
                                        releaseCertificates: ["0acb1c46de74d11b11da98b935a0464cea574b0b"],
                                        assetSuffix: ".zip"))
    private var updateWatch: AnyCancellable?
    private var openFan: (corner: Corner, items: [Assignment])?
    private var pendingFan: DispatchWorkItem?   // a pressed fan appears only if the press is not a plain click
    private var press: (down: CGEvent, time: Double)?
    private var picked = false
    private static let replayed: Int64 = 0x446F7462   // marks the clicks Dotork gives back
    private var hapticMark = -1
    private var clickTap: CFMachPort?
    private var swallowedDown = false
    private var slideRefusal: String?               // why the current swipe may do nothing
    private var seenTouch = false
    private var toggled: Set<String> = []          // toggles whose next tap runs their second action
    private var showFailure: () -> Void = {}       // the light of the last gesture says it went wrong
    private var gesture = ""                   // the slot of the last gesture, for DOTORK_GESTURE
    private var pendingTap: DispatchWorkItem?   // a single tap waits in a corner that also has a double tap

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        UserDefaults.standard.set(AXIsProcessTrusted(), forKey: "hadAccessAtStart")   // for checking after updates

        if CommandLine.arguments.contains("--demo") {
            showcase(settings)
            settings.show()
            return
        }
        settings.onChange = { [weak self] in self?.apply() }
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        apply()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated {
                self?.frontApp = id
                self?.apply(announce: true)
            }
        }
        brightness.onChange = { [weak self] v in
            guard let self = self else { return }
            self.light.showLevel(v, side: self.slidingSide, of: Assignment(id: "brightness"))
            self.click(at: v)
        }
        Trackpad.onFrame = { [weak self] touches, time in self?.frame(touches, time) }
        if !Trackpad.start() {
            let alert = NSAlert()
            alert.messageText = L("Не вдалося підключитися до трекпада", "Cannot reach the trackpad")
            alert.informativeText = L("Ця версія macOS не дає доступу до дотиків. Перевір, чи є нова версія Dotork.",
                                      "This version of macOS does not share touches. Check for a newer Dotork.")
            alert.runModal()
        }
        Trackpad.watch()
        installClickFilter()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.installClickFilter()
                self?.settings.refresh()
            }
        }
        watchUpdates()
        // Opened by hand: show the window. Started with the Mac: stay quiet.
        if !Self.startedAtLogin { settings.show(mode: mode) }
    }

    private func watchUpdates() {
        updater.onInstallFailed = { [weak self] _, reason in self?.tell(L("Оновлення не встановилось", "The update was not installed"), reason) }
        updateWatch = updater.$available.receive(on: DispatchQueue.main).sink { [weak self] release in
            guard let self = self else { return }
            self.settings.update = release.map { r in (r.version, { self.updater.install() }) }
        }
        settings.checkUpdates = { [weak self] in
            guard let self = self else { return }
            Task { @MainActor in
                await self.updater.check()
                if self.updater.available != nil { return }
                if let problem = self.updater.checkError {
                    self.tell(L("Не вдалося перевірити оновлення", "Cannot check for updates"), problem)
                } else {
                    self.tell(L("У тебе остання версія", "You have the latest version"), "Dotork \(Updater.current)")
                }
            }
        }
        updater.start()
    }

    private func tell(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    private static var startedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            return true
        }
        return SMAppService.mainApp.status == .enabled && ProcessInfo.processInfo.systemUptime < 180
    }

    /// The menu bar menus shown while the window is open.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            holder.submenu = menu
            main.addItem(holder)
        }
        submenu("Dotork", [(L("Сховати Dotork", "Hide Dotork"), #selector(NSApplication.hide(_:)), "h"),
                           (L("Вийти з Dotork (жести вимкнуться)", "Quit Dotork (turns gestures off)"), #selector(NSApplication.terminate(_:)), "q")])
        submenu(L("Вікно", "Window"), [(L("Закрити", "Close"), #selector(NSWindow.performClose(_:)), "w"),
                          (L("Згорнути", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m")])
        return main
    }

    /// dotork://on, dotork://off, dotork://toggle, dotork://settings — for Shortcuts, Raycast and the like.
    /// Deliberately nothing that runs an action: a link on a web page must not be able to do things.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "dotork" {
            let command = (url.host ?? url.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            switch command {
            case "on", "off", "toggle":
                Store.shared.enabled = command == "toggle" ? !Store.shared.enabled : command == "on"
                apply()
                light.showMode(Store.shared.enabled ? L("Жести ввімкнено", "Gestures on") : L("Жести вимкнено", "Gestures off"))
            case "settings":
                settings.show(mode: mode)
            case "mode":
                // dotork://mode/auto follows the app in front again; dotork://mode/<id> keeps one mode on.
                let id = url.pathComponents.dropFirst().first ?? "auto"
                let setup = Store.shared.setup
                guard id == "auto" || setup.profile(id) != nil else { break }
                Store.shared.edit { $0.pinned = id == "auto" ? nil : id }
                apply()
                light.showMode(id == "auto" ? L("Режим за програмою", "Mode follows the app") : setup.profile(id)?.title ?? "")
            default:
                break
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show(mode: mode)
        return false
    }

    private func apply(announce: Bool = false) {
        let setup = Store.shared.setup
        let next = setup.profileID(for: frontApp)
        if announce && next != mode && Store.shared.enabled { light.showMode(setup.profile(next)?.title ?? "") }
        mode = next
        func used(_ slot: Slot) -> Bool { setup.resolve(slot, in: next).id != "none" }
        recognizer.enabled = Store.shared.enabled
        recognizer.speed = Store.shared.speed
        Config.zoneScale = Store.shared.zoneScale
        recognizer.activeCorners = Set(Corner.allCases.filter { used(.tap($0)) })
        recognizer.doubleCorners = Set(Corner.allCases.filter { used(.double($0)) })
        recognizer.tapEdges = Set(Side.allCases.filter { used(.mid($0)) })
        var fans: [Corner: Int] = [:]
        for c in Corner.allCases {
            let hold = setup.resolve(.hold(c), in: next)
            if hold.id == "fan", let n = hold.items?.count, n > 0 { fans[c] = n }
        }
        recognizer.fans = fans
        recognizer.fanOnPress = Store.shared.fanOnPress
        recognizer.holdCorners = Set(Corner.allCases.filter { used(.hold($0)) && fans[$0] == nil })
        recognizer.activeEdges = Set(Side.allCases.filter { used(.edge($0)) })
    }

    private func frame(_ touches: [Touch], _ time: Double) {
        if !seenTouch && !touches.isEmpty {
            seenTouch = true
            UserDefaults.standard.set(Date(), forKey: "lastTouchSeen")
            settings.touched()
        }
        if settings.window.isVisible { settings.pad.fingers = touches }
        let context = Context(
            secondsSinceTyping: CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown),
            buttonDown: CGEventSource.buttonState(.hidSystemState, button: .left))
        for event in recognizer.handle(touches, time: time, context: context) { perform(event) }
        // Keep the pointer still while a level is being changed.
        if recognizer.isActive || recognizer.isFanOpen, let p = cursorLock { CGWarpMouseCursorPosition(p) }
    }

    private func perform(_ event: GestureEvent) {
        switch event {
        case .began(let side):
            cursorLock = CGEvent(source: nil)?.location
            hapticMark = -1
            slidingSide = side
            sliding = Store.shared.setup.resolve(.edge(side), in: mode)
            stepper = Stepper()
            flick = Flick()
            if sliding.id == "volume" { volume = Volume.level ?? -1 }
            trial = (sliding.id == "volume" ? Volume.level : Brightness.level) ?? 0.5
            slideRefusal = refusal(sliding)
            if let no = slideRefusal {
                if AppControl.access == .none { settings.show(mode: mode) } else { light.showTap(side, label: no) }
            }
        case .slide(let side, let delta):
            slide(side, delta)
        case .tap(let corner):
            pendingTap?.cancel()
            pendingTap = nil
            let action = Store.shared.setup.resolve(.tap(corner), in: mode)
            if recognizer.doubleCorners.contains(corner) {
                // Wait: a second tap would make it a double tap.
                guard action.id != "none" else { return }
                let later = DispatchWorkItem { [weak self] in
                    self?.pendingTap = nil
                    self?.gesture = Slot.tap(corner).rawValue
                    self?.run(action, from: corner)
                }
                pendingTap = later
                DispatchQueue.main.asyncAfter(deadline: .now() + Config.doubleTapWindow + Config.doubleTapGrace, execute: later)
            } else {
                gesture = Slot.tap(corner).rawValue
                run(action, from: corner)
            }
        case .doubleTap(let corner):
            pendingTap?.cancel()
            pendingTap = nil
            gesture = Slot.double(corner).rawValue
            run(Store.shared.setup.resolve(.double(corner), in: mode), from: corner)
        case .edgeTap(let side):
            gesture = Slot.mid(side).rawValue
            run(Store.shared.setup.resolve(.mid(side), in: mode), from: nil, edge: side)
        case .hold(let corner):
            gesture = Slot.hold(corner).rawValue
            run(Store.shared.setup.resolve(.hold(corner), in: mode), from: corner)
        case .ended:
            cursorLock = nil
        case .fanOpen(let corner):
            let items = Store.shared.setup.resolve(.hold(corner), in: mode).items ?? []
            openFan = (corner, items)
            cursorLock = CGEvent(source: nil)?.location
            let appear = DispatchWorkItem { [weak self] in
                self?.pendingFan = nil
                self?.light.openFan(corner, items)
            }
            pendingFan = appear
            if press == nil {
                tick(.levelChange)
                appear.perform()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: appear)
            }
        case .fanPick(let i):
            if i != nil {
                picked = true
                if let waiting = pendingFan { waiting.perform(); waiting.cancel() }
                tick(.alignment)
            }
            light.pickFan(i)
        case .fanClose(let i):
            let fan = openFan
            closeFan()
            if let fan = fan, let i = i, i < fan.items.count {
                gesture = Slot.hold(fan.corner).rawValue
                run(fan.items[i], from: fan.corner)
            }
        }
    }

    private func closeFan() {
        pendingFan?.cancel()
        pendingFan = nil
        openFan = nil
        cursorLock = nil
        light.closeFan()
    }

    /// A quick press that chose nothing was an ordinary click in the corner: give it back.
    private func replayClick(_ down: CGEvent, _ up: CGEvent) {
        for e in [down, up] {
            e.setIntegerValueField(.eventSourceUserData, value: Self.replayed)
            e.post(tap: .cgSessionEventTap)
        }
    }

    private func slide(_ side: Side, _ delta: Float) {
        if Store.shared.rehearsal, sliding.id == "brightness" || sliding.id == "volume" {
            // Trying gestures out: the light follows the finger, the real level stays.
            trial = min(1, max(0, trial + delta))
            light.showLevel(trial, side: side, of: sliding)
            click(at: trial)
            return
        }
        switch sliding.id {
        case "brightness":
            brightness.change(by: delta)
        case "volume":
            guard volume >= 0 else {   // no software volume: fall back to the media keys
                if abs(delta) > 0.01 { Keys.media(delta > 0 ? 0 : 1) }
                return
            }
            volume = min(1, max(0, volume + delta))
            Volume.set(volume)
            light.showLevel(volume, side: side, of: sliding)
            click(at: volume)
        case "step":
            let steps = stepper.add(delta)
            guard steps != 0, sliding.keys.count == 2, slideRefusal == nil || Store.shared.rehearsal else { return }
            if !Store.shared.rehearsal {
                for _ in 0..<min(abs(steps), 4) { Keys.press(sliding.keys[steps > 0 ? 0 : 1]) }
            }
            light.showStep(position: recognizer.position, side: side, forward: steps > 0, of: sliding)
            tick(.alignment)
        case "pair":
            guard let items = sliding.items, items.count == 2 else { return }
            let steps = sliding.repeats == true ? stepper.add(delta) : flick.add(delta)
            guard steps != 0 else { return }
            let action = items[steps > 0 ? 0 : 1]
            guard action.id != "none" else { return }
            tick(.alignment)
            if Store.shared.rehearsal {
                light.showStep(position: recognizer.position, side: side, forward: steps > 0, of: action)
                return
            }
            if refusal(action) != nil { return }
            let isKey = action.id == "key"
            showFailure = { [weak self] in self?.light.showTap(side, label: Self.failed) }
            gesture = Slot.edge(side).rawValue + (steps > 0 ? ".forward" : ".back")
            for _ in 0..<(isKey ? min(abs(steps), 4) : 1) {
                if execute(action) == Self.failed { showFailure(); return }
            }
            if action.isCapture { return }          // keep our light out of the picture
            light.showStep(position: recognizer.position, side: side, forward: steps > 0, of: action)
        default:
            break
        }
    }

    private func tick(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        if Store.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now) }
    }

    /// A tick at every tenth of the scale.
    private func click(at value: Float) {
        let mark = Int((value * 10).rounded(.down))
        if mark != hapticMark && hapticMark >= 0 && Store.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        hapticMark = mark
    }

    private static let failed = L("Не вдалося", "Failed")

    /// Why macOS would not let this action through, or nil when it may run.
    private func refusal(_ action: Assignment) -> String? {
        guard action.needsAccessibility else { return nil }
        switch AppControl.access {
        case .none: return L("Потрібен дозвіл", "Needs permission")
        case .allApps: return nil
        case .chosenApps:
            return !action.targetsFrontApp || AppControl.reaches(frontApp) ? nil : L("Програму не дозволено", "App not allowed")
        }
    }

    private func run(_ action: Assignment, from corner: Corner?, edge: Side? = nil) {
        func show(_ label: String) {
            if let c = corner { light.flash(c, action, label: label) }
            else if let s = edge, !label.isEmpty { light.showTap(s, label: label) }
        }
        showFailure = { show(Self.failed) }
        guard action.id != "none" else { return }
        if Store.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        if Store.shared.rehearsal {     // trying gestures out: show what would happen, do nothing
            show(action.title)
            return
        }
        if let no = refusal(action) {
            show(no)
            if AppControl.access == .none { settings.show(mode: mode) }
            return
        }
        let label = execute(action)
        show(action.isCapture ? "" : label)
    }

    /// What the user's own scripts are told about the gesture.
    private var scriptEnvironment: [String: String] {
        ["DOTORK_MODE": mode, "DOTORK_APP": frontApp ?? "", "DOTORK_GESTURE": gesture]
    }

    /// Returns what to show next to the light.
    @discardableResult
    private func execute(_ action: Assignment) -> String {
        func press(_ s: (CGKeyCode, CGEventFlags), after delay: Double = 0) {
            if delay == 0 { Keys.press(s.0, s.1) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Keys.press(s.0, s.1) } }
        }
        // A capture waits until the light has faded.
        let fade = 0.55
        switch action.id {
        case "pause": Keys.media(16)
        case "next": Keys.media(17)
        case "previous": Keys.media(18)
        case "mute":
            if let muted = Volume.muted {
                Volume.setMuted(!muted)
                return muted ? L("Звук увімкнено", "Sound on") : L("Без звуку", "Muted")
            }
        case "shot.area": press((21, [.maskCommand, .maskShift]), after: fade)
        case "shot.screen": press((20, [.maskCommand, .maskShift]), after: fade)
        case "shot.panel": press((23, [.maskCommand, .maskShift]), after: fade)
        case "lock": press((12, [.maskCommand, .maskControl]))
        case "mission": MissionControl.open(nil)
        case "desktop": MissionControl.open("1")
        case "windows": MissionControl.open("2")
        case "shepit": press(AppShortcut.shepit)
        case "shepit.mode": press(AppShortcut.shepitMode)
        case "kadr": press(AppShortcut.kadr("area", 18), after: fade)
        case "kadr.window": press(AppShortcut.kadr("window", 19), after: fade)
        case "kadr.screen": press(AppShortcut.kadr("fullscreen", 20), after: fade)
        case "kadr.video": press(AppShortcut.kadr("recordVideo", 23), after: fade)
        case "kadr.history": press(AppShortcut.kadr("history", 4))
        case "bufer": press(AppShortcut.bufer)
        case "bufer.plain": press(AppShortcut.buferPlain)
        case "space.prev": press((123, .maskControl))
        case "space.next": press((124, .maskControl))
        case "fullscreen": press((3, [.maskCommand, .maskControl]))
        case "spotlight": press((49, .maskCommand))
        case "launchpad": Launch.launchpad()
        case "theme": Launch.toggleTheme()
        case "display.sleep": Launch.displaySleep()
        case "screensaver": Launch.screensaver()
        case "shortcut":
            if !Launch.shortcut(action.text ?? "", failed: showFailure) { return Self.failed }
        case "url":
            if !Launch.open(action.text ?? "") { return Self.failed }
        case "script":
            if !Launch.script(action.text ?? "", environment: scriptEnvironment, failed: showFailure) { return Self.failed }
        case "action":
            if !ActionsFolder.run(action.path ?? "", environment: scriptEnvironment, failed: showFailure) { return Self.failed }
        case "chain":
            // One after another, a moment apart, so each app has time to react. A capture fires late
            // (it waits for the light to fade), so the step after it waits longer. So does the step after a search,
            // which needs the clipboard for a moment to read the selection.
            var delay = 0.0
            let showFailure = self.showFailure
            for step in action.items ?? [] where step.id != "none" {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    if self?.execute(step) == Self.failed { showFailure() }
                }
                delay += step.isCapture ? fade + 0.3 : step.id == "search" ? 0.5 : 0.3
            }
        case "toggle":
            let steps = (action.items ?? []).filter { $0.id != "none" }
            guard let first = steps.first else { break }
            let key = mode + "|" + gesture + "|" + steps.map(\.title).joined(separator: "|")
            let second = toggled.contains(key) && steps.count > 1
            if second { toggled.remove(key) } else { toggled.insert(key) }
            return execute(second ? steps[1] : first)
        case let id where id.hasPrefix("win."):
            if !WindowTile.move(String(id.dropFirst(4))) { return Self.failed }
        case "app.close": press((13, .maskCommand))
        case "app.minimize": press((46, .maskCommand))
        case "app.hide": press((4, .maskCommand))
        case "nav.back": press((33, .maskCommand))
        case "nav.forward": press((30, .maskCommand))
        case "click.right": Mouse.click(right: true)
        case "click.middle": Mouse.click(right: false)
        case "layout": press((49, .maskControl))
        case "date": Typing.paste(Typing.today)
        case "text": Typing.paste(action.text ?? "")
        case "search": Typing.search(showFailure)
        case "webhook":
            var info = scriptEnvironment
            info["DOTORK_ACTION"] = action.title
            if !Webhook.send(action.text ?? "", info, failed: showFailure) { return Self.failed }
        case "app", "file": NSWorkspace.shared.open(URL(fileURLWithPath: action.path ?? ""))
        case "key": if let k = action.keys.first { Keys.press(k) }
        default: break
        }
        return action.title
    }

    // Tap to click turns a corner tap into a click under the pointer: swallow it.
    private func installClickFilter() {
        guard clickTap == nil, AXIsProcessTrusted() else { return }
        let mask = [CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged]
            .reduce(CGEventMask(0)) { $0 | CGEventMask(1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, info in
            let me = Unmanaged<AppDelegate>.fromOpaque(info!).takeUnretainedValue()
            return me.filter(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        clickTap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap = clickTap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown:
            if event.getIntegerValueField(.eventSourceUserData) == Self.replayed { return false }
            // A press in a fan corner opens the fan instead of clicking.
            if let events = recognizer.press() {
                swallowedDown = true
                if !events.isEmpty, let down = event.copy() {
                    press = (down, ProcessInfo.processInfo.systemUptime)
                    picked = false
                }
                DispatchQueue.main.async { [weak self] in events.forEach { self?.perform($0) } }
                return true
            }
            if recognizer.shouldSwallowClick {
                swallowedDown = true
                return true
            }
        case .leftMouseDragged where swallowedDown:
            return true
        case .leftMouseUp where swallowedDown:
            swallowedDown = false
            if let p = press, !picked, ProcessInfo.processInfo.systemUptime - p.time < 0.35, let up = event.copy() {
                recognizer.dismissFan()
                DispatchQueue.main.async { [weak self] in
                    self?.closeFan()
                    self?.replayClick(p.down, up)
                }
            }
            press = nil
            return true
        default: break
        }
        return false
    }

}


// `Dotork --login on|off|status`: "open with the Mac" from the command line, for moving the app.
if let i = CommandLine.arguments.firstIndex(of: "--login") {
    let what = CommandLine.arguments.dropFirst(i + 1).first ?? "status"
    do {
        if what == "on" { try SMAppService.mainApp.register() }
        if what == "off" { try SMAppService.mainApp.unregister() }
    } catch { print("Помилка: \(error.localizedDescription)") }
    print(SMAppService.mainApp.status == .enabled ? "Запуск разом із Маком: увімкнено" : "Запуск разом із Маком: вимкнено")
    exit(0)
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    if CommandLine.arguments.contains("--selftest") { exit(selftest()) }
    if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--snapshot" {
        snapshot(to: CommandLine.arguments[2])
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
