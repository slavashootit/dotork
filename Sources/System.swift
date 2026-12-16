// Volume (CoreAudio), brightness (DisplayServices), media keys and app shortcuts.
import Cocoa
import CoreAudio
import AudioToolbox

enum Volume {
    private static var device: AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal,
                                           mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return err == noErr && id != 0 ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// nil when the output has no software volume (many HDMI monitors).
    static var level: Float? {
        guard let d = device else { return nil }
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(d, &a),
              AudioObjectIsPropertySettable(d, &a, &settable) == noErr, settable.boolValue,
              AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v
    }

    static func set(_ value: Float) {
        guard let d = device else { return }
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var v = Float32(min(1, max(0, value)))
        AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        if v > 0, muted == true { setMuted(false) }
    }

    static var muted: Bool? {
        guard let d = device else { return nil }
        var a = address(kAudioDevicePropertyMute)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(d, &a), AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr
        else { return nil }
        return v != 0
    }

    static func setMuted(_ muted: Bool) {
        guard let d = device else { return }
        var a = address(kAudioDevicePropertyMute)
        var v: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }
}

/// Built-in display only.
final class Brightness {
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn = lib.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn = lib.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

    private var smoother: Smoother?
    private var timer: Timer?
    private var lastTick = 0.0
    var onChange: ((Float) -> Void)?

    static var builtIn: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: Float? {
        guard let get = getFn, let display = builtIn else { return nil }
        var v: Float = 0
        return get(display, &v) == 0 ? v : nil
    }

    func change(by delta: Float) {
        guard let get = Self.getFn, Self.setFn != nil, let display = Self.builtIn else { return }
        if smoother == nil {
            var current: Float = 0
            _ = get(display, &current)
            smoother = Smoother(value: current)
        }
        smoother?.add(delta)
        onChange?(smoother!.current)
        if timer == nil {
            lastTick = ProcessInfo.processInfo.systemUptime
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick(display) }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func tick(_ display: CGDirectDisplayID) {
        guard var s = smoother, let set = Self.setFn else { return stop() }
        let now = ProcessInfo.processInfo.systemUptime
        let v = s.step(dt: now - lastTick)
        lastTick = now
        smoother = s
        _ = set(display, v)
        onChange?(v)
        if s.settled { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        smoother = nil
    }
}

enum Keys {
    /// Media key (play/pause, volume). Needs Accessibility.
    static func media(_ key: Int32) {
        for down in [true, false] {
            let flags: UInt = down ? 0xa00 : 0xb00
            let data1 = (Int(key) << 16) | ((down ? 0xa : 0xb) << 8)
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: flags),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }

    static func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        var flags = flags
        if (123...126).contains(code) { flags.formUnion([.maskNumericPad, .maskSecondaryFn]) }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    static func press(_ s: Shortcut) { press(CGKeyCode(s.code), CGEventFlags(rawValue: s.flags)) }
}

enum MissionControl {
    /// nil: all windows, "1": the desktop, "2": the windows of the app in front.
    static func open(_ argument: String?) {
        let how = NSWorkspace.OpenConfiguration()
        how.arguments = argument.map { [$0] } ?? []
        how.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                                           configuration: how)
    }
}

/// Shortcuts are read from the apps' own settings, so changing them there keeps Dotork working.
enum AppShortcut {
    static var shepit: (CGKeyCode, CGEventFlags) {
        let path = NSHomeDirectory() + "/Library/Application Support/Shepit/settings.json"
        if let data = FileManager.default.contents(atPath: path),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = json["toggleShortcut"] as? [String: Any],
           let code = s["keyCode"] as? Int, let mods = s["modifiers"] as? Int {
            return (CGKeyCode(code), CGEventFlags(rawValue: UInt64(mods)))
        }
        return (49, .maskAlternate)
    }

    static var shepitMode: (CGKeyCode, CGEventFlags) {
        let path = NSHomeDirectory() + "/Library/Application Support/Shepit/settings.json"
        if let data = FileManager.default.contents(atPath: path),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = json["changeModeShortcut"] as? [String: Any],
           let code = s["keyCode"] as? Int, let mods = s["modifiers"] as? Int {
            return (CGKeyCode(code), CGEventFlags(rawValue: UInt64(mods)))
        }
        return (40, [.maskAlternate, .maskShift])
    }

    /// `name` is Kadr's own action name; the fallback is Kadr's default ⌥⇧ key.
    static func kadr(_ name: String, _ fallback: CGKeyCode) -> (CGKeyCode, CGEventFlags) {
        if let data = CFPreferencesCopyAppValue("hotkey.\(name)" as CFString, "com.slava.kadr" as CFString) as? Data,
           let c = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let code = c["keyCode"] as? Int, let mods = c["modifiers"] as? Int {
            return (CGKeyCode(code), carbon(mods))
        }
        return (fallback, [.maskAlternate, .maskShift])
    }

    static var bufer: (CGKeyCode, CGEventFlags) { buferKey("showShortcut", [.maskCommand, .maskShift]) }
    static var buferPlain: (CGKeyCode, CGEventFlags) {
        buferKey("plainShortcut", [.maskCommand, .maskShift, .maskAlternate])
    }

    private static func buferKey(_ key: String, _ fallback: CGEventFlags) -> (CGKeyCode, CGEventFlags) {
        if let s = CFPreferencesCopyAppValue(key as CFString, "com.slava.bufer" as CFString) as? [String: Any],
           let code = s["code"] as? Int, let mods = s["mods"] as? Int {
            return (CGKeyCode(code), carbon(mods))
        }
        return (9, fallback)
    }

    private static func carbon(_ m: Int) -> CGEventFlags {
        var f: CGEventFlags = []
        if m & 256 != 0 { f.insert(.maskCommand) }
        if m & 512 != 0 { f.insert(.maskShift) }
        if m & 2048 != 0 { f.insert(.maskAlternate) }
        if m & 4096 != 0 { f.insert(.maskControl) }
        return f
    }
}

/// Actions that start another program: Shortcuts, a shell command, the system appearance, the display.
enum Launch {
    /// Runs in the background; the output is thrown away. Returns false when it could not start.
    @discardableResult
    static func run(_ tool: String, _ arguments: [String], environment: [String: String] = [:],
                    failed: (() -> Void)? = nil) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        if !environment.isEmpty {
            p.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        if let failed = failed {
            // A wrong shortcut name or a broken command only shows when the program ends.
            p.terminationHandler = { done in
                if done.terminationStatus != 0 { DispatchQueue.main.async(execute: failed) }
            }
        }
        do { try p.run(); return true } catch { return false }
    }

    /// A shortcut from the Shortcuts app, by its name.
    static func shortcut(_ name: String, failed: (() -> Void)? = nil) -> Bool {
        run("/usr/bin/shortcuts", ["run", name], failed: failed)
    }

    /// The user's own command, in their login shell so their PATH works.
    static func script(_ command: String, environment: [String: String] = [:], failed: (() -> Void)? = nil) -> Bool {
        run("/bin/zsh", ["-lc", command], environment: environment, failed: failed)
    }

    static func displaySleep() { run("/usr/bin/pmset", ["displaysleepnow"]) }

    /// Dark or light mode. macOS asks once for permission to control System Events.
    static func toggleTheme() {
        let source = "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        run("/usr/bin/osascript", ["-e", source])
    }

    /// Launchpad until macOS 15, the Apps window after it.
    static func launchpad() {
        for path in ["/System/Applications/Launchpad.app", "/System/Applications/Apps.app"]
        where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
    }

    static func screensaver() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
    }

    /// Any address the Mac can open: a web page, mailto:, obsidian:// and so on. A bare domain becomes https.
    static func open(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let url = URL(string: t.contains(":") ? t : "https://" + t) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

/// ~/Library/Application Support/Dotork/Actions: the user's own scripts, each one appears as an action.
/// A script gets DOTORK_MODE (the mode in effect), DOTORK_APP (the app in front) and DOTORK_GESTURE.
enum ActionsFolder {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Dotork/Actions", isDirectory: true)
    }

    /// Files in the folder, by name. Hidden files and the read-me are left out.
    static func list() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files.filter { $0.lastPathComponent != readme }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static let readme = "README.txt"

    /// Makes the folder with a read-me and an example the first time, then shows it in Finder.
    static func reveal() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
            let text = L("""
            Кожен файл у цій теці з’являється в меню дій Dotork, у розділі «Моя тека дій».

            • Скрипт (.sh, .zsh, .py з рядком #! і правом на виконання) запускається у фоні.
            • .scpt чи .applescript виконується як AppleScript.
            • Будь-який інший файл просто відкривається.

            Скрипт отримує змінні: DOTORK_MODE (режим), DOTORK_APP (програма попереду), DOTORK_GESTURE (який жест).
            """, """
            Every file in this folder appears in the Dotork action menu, under "My actions folder".

            • A script (.sh, .zsh, .py with a #! line and execute permission) runs in the background.
            • .scpt or .applescript runs as AppleScript.
            • Any other file is simply opened.

            A script gets DOTORK_MODE (the mode), DOTORK_APP (the app in front) and DOTORK_GESTURE (which gesture).
            """)
            try? text.write(to: url.appendingPathComponent(readme), atomically: true, encoding: .utf8)
            let example = url.appendingPathComponent(L("Приклад – сповіщення.sh", "Example – notification.sh"))
            let script = "#!/bin/zsh\nosascript -e \"display notification \\\"$DOTORK_GESTURE · $DOTORK_APP\\\" with title \\\"Dotork\\\"\"\n"
            try? script.write(to: example, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: example.path)
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Runs, evaluates or opens one file of the folder.
    static func run(_ path: String, environment: [String: String], failed: (() -> Void)? = nil) -> Bool {
        let fm = FileManager.default
        var folder: ObjCBool = false
        // Only what lies in the folder itself: settings from someone else's file must not point anywhere else.
        guard URL(fileURLWithPath: path).standardizedFileURL.deletingLastPathComponent().path == url.standardizedFileURL.path
        else { return false }
        guard fm.fileExists(atPath: path, isDirectory: &folder) else { return false }
        if folder.boolValue || path.hasSuffix(".app") { return NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
        let ext = (path as NSString).pathExtension.lowercased()
        if ext == "scpt" || ext == "applescript" { return Launch.run("/usr/bin/osascript", [path], environment: environment, failed: failed) }
        if fm.isExecutableFile(atPath: path) { return Launch.run(path, [], environment: environment, failed: failed) }
        return NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}

/// Clicks at the pointer, for the buttons a trackpad tap cannot give.
enum Mouse {
    static func click(right: Bool) {
        let at = CGEvent(source: nil)?.location ?? .zero
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) =
            right ? (.rightMouseDown, .rightMouseUp, .right) : (.otherMouseDown, .otherMouseUp, .center)
        for type in [down, up] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: button)?.post(tap: .cghidEventTap)
        }
    }
}

/// Typing through the clipboard: put the text there, press ⌘V, then give the clipboard back as it was.
/// Steps of a chain overlap, so they share one saved clipboard and only the last of them gives it back.
enum Typing {
    /// Replaced by the self-check, which must not touch the real clipboard or press keys.
    static var board = NSPasteboard.general
    static var press: (CGKeyCode, CGEventFlags) -> Void = { Keys.press($0, $1) }

    private static var original: [NSPasteboardItem]?   // what the user had; nil: nothing is borrowed
    private static var ours = 0                        // the clipboard's change count after our own last change
    private static var turn = 0

    private static func saved() -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { old in
            let copy = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }

    /// Remembers the clipboard, unless what is there now is our own text from a moment ago.
    private static func borrow() -> Int {
        if original == nil || board.changeCount != ours { original = saved() }
        ours = board.changeCount
        turn += 1
        return turn
    }

    /// Does nothing when a later step still needs the clipboard, or when something new was copied meanwhile.
    private static func giveBack(_ borrowed: Int) {
        guard borrowed == turn, let items = original else { return }
        original = nil
        guard board.changeCount == ours else { return }
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
    }

    static func paste(_ text: String) {
        let borrowed = borrow()
        board.clearContents()
        board.setString(text, forType: .string)
        ours = board.changeCount
        press(9, .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { giveBack(borrowed) }
    }

    static var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// The selected text, read with ⌘C. Nothing selected: nil.
    static func selection(_ done: @escaping (String?) -> Void) {
        let borrowed = borrow(), count = board.changeCount
        press(8, .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let copied = board.changeCount != count
            let text = copied ? board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            ours = board.changeCount
            giveBack(borrowed)
            done(text?.isEmpty == false ? text : nil)
        }
    }

    static func search(_ failed: @escaping () -> Void) {
        selection { text in
            guard let text = text, var parts = URLComponents(string: "https://www.google.com/search") else { failed(); return }
            parts.queryItems = [URLQueryItem(name: "q", value: String(text.prefix(300)))]
            if let url = parts.url { NSWorkspace.shared.open(url) } else { failed() }
        }
    }
}

/// A request to an address, for Home Assistant, n8n, Zapier and the like. The body says which gesture it was.
enum Webhook {
    static func send(_ address: String, _ info: [String: String], failed: @escaping () -> Void) -> Bool {
        let t = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: info)
        URLSession.shared.dataTask(with: request) { _, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if error != nil || !(200..<300).contains(code) { DispatchQueue.main.async(execute: failed) }
        }.resume()
        return true
    }
}

/// Moves the front window to a half, a quarter, the whole screen or its middle. Uses Accessibility.
@MainActor
enum WindowTile {
    static func move(_ how: String) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let found = value, CFGetTypeID(found) == AXUIElementGetTypeID() else { return false }
        let window = found as! AXUIElement
        guard let primary = NSScreen.screens.first?.frame.height else { return false }

        // Accessibility counts from the top left of the main screen, Cocoa from the bottom left.
        var origin = CGPoint.zero, size = CGSize.zero
        if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success, let v = value {
            AXValueGetValue(v as! AXValue, .cgPoint, &origin)
        }
        if AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success, let v = value {
            AXValueGetValue(v as! AXValue, .cgSize, &size)
        }
        let middle = CGPoint(x: origin.x + size.width / 2, y: primary - (origin.y + size.height / 2))
        let screen = NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main
        guard let f = screen?.visibleFrame else { return false }

        let w = f.width / 2, h = f.height / 2
        let target: CGRect
        switch how {
        case "left": target = CGRect(x: f.minX, y: f.minY, width: w, height: f.height)
        case "right": target = CGRect(x: f.midX, y: f.minY, width: w, height: f.height)
        case "top": target = CGRect(x: f.minX, y: f.midY, width: f.width, height: h)
        case "bottom": target = CGRect(x: f.minX, y: f.minY, width: f.width, height: h)
        case "topLeft": target = CGRect(x: f.minX, y: f.midY, width: w, height: h)
        case "topRight": target = CGRect(x: f.midX, y: f.midY, width: w, height: h)
        case "bottomLeft": target = CGRect(x: f.minX, y: f.minY, width: w, height: h)
        case "bottomRight": target = CGRect(x: f.midX, y: f.minY, width: w, height: h)
        case "fill": target = f
        case "center":
            let s = CGSize(width: min(size.width, f.width), height: min(size.height, f.height))
            target = CGRect(x: f.midX - s.width / 2, y: f.midY - s.height / 2, width: s.width, height: s.height)
        default: return false
        }
        var newOrigin = CGPoint(x: target.minX, y: primary - target.maxY), newSize = target.size
        guard let p = AXValueCreate(.cgPoint, &newOrigin), let s = AXValueCreate(.cgSize, &newSize) else { return false }
        // Size, place, size again: some apps refuse a size that would not fit where the window still is.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        let placed = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        return placed == .success
    }
}
