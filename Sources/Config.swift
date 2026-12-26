// What each gesture does, and the per-app modes. No system calls: covered by Tests/main.swift.
import Foundation

/// The interface is in Ukrainian or English, by the first language of the Mac. `--lang en` overrides it.
enum Language {
    static let isUkrainian: Bool = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--lang"), i + 1 < args.count { return args[i + 1] == "uk" }
        return Locale.preferredLanguages.first?.hasPrefix("uk") == true
    }()
}

func L(_ uk: String, _ en: String) -> String { Language.isUkrainian ? uk : en }

struct Shortcut: Codable, Equatable {
    var code: Int
    var flags: UInt64   // same bits as CGEventFlags and NSEvent.ModifierFlags

    static let shift: UInt64 = 1 << 17, control: UInt64 = 1 << 18, option: UInt64 = 1 << 19, command: UInt64 = 1 << 20

    private static let names: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩", 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥",
        49: L("Пробіл", "Space"), 50: "`", 51: "⌫", 53: "Esc", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 115: "Home", 116: "PgUp", 117: "⌦", 118: "F4", 119: "End",
        120: "F2", 121: "PgDn", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑"]

    var label: String {
        var s = ""
        if flags & Self.control != 0 { s += "⌃" }
        if flags & Self.option != 0 { s += "⌥" }
        if flags & Self.shift != 0 { s += "⇧" }
        if flags & Self.command != 0 { s += "⌘" }
        return s + (Self.names[code] ?? L("клавіша \(code)", "key \(code)"))
    }
}

/// One action for one gesture. `keys`: one shortcut for "key", forward then back for "step".
struct Assignment: Codable, Equatable {
    var id: String
    var keys: [Shortcut] = []
    var path: String?
    var name: String?
    var items: [Assignment]?    // "fan": the actions offered by the corner; "pair": swipe up or right, then down or left
    var repeats: Bool?          // "pair": run again and again while the finger keeps moving
    var text: String?           // "shortcut": its name in Shortcuts; "url": the address; "script": the shell command

    static let maxFan = 5
    static func fan(_ items: [Assignment], _ name: String? = nil) -> Assignment { Assignment(id: "fan", name: name, items: items) }

    /// Any two actions, one for each direction of a swipe.
    static func pair(_ forward: Assignment, _ back: Assignment, repeats: Bool = false) -> Assignment {
        Assignment(id: "pair", items: [forward, back], repeats: repeats ? true : nil)
    }

    /// Several actions one after another. Steps are plain actions: no fan, pair or chain inside.
    static let maxChain = 5
    static func chain(_ items: [Assignment], _ name: String? = nil) -> Assignment { Assignment(id: "chain", name: name, items: items) }
    /// One action on the first tap, the other on the next, and so on: record and stop, on and off.
    static func toggle(_ items: [Assignment], _ name: String? = nil) -> Assignment { Assignment(id: "toggle", name: name, items: items) }

    static let none = Assignment(id: "none")
    static func key(_ code: Int, _ flags: UInt64 = 0, _ name: String? = nil) -> Assignment {
        Assignment(id: "key", keys: [Shortcut(code: code, flags: flags)], name: name)
    }

    enum StepPreset: CaseIterable { case frames, cuts, zoom, undo, tabs }

    static func step(_ p: StepPreset) -> Assignment {
        func make(_ name: String, _ f: (Int, UInt64), _ b: (Int, UInt64)) -> Assignment {
            Assignment(id: "step", keys: [Shortcut(code: f.0, flags: f.1), Shortcut(code: b.0, flags: b.1)], name: name)
        }
        let cmd = Shortcut.command, ctrl = Shortcut.control, shift = Shortcut.shift
        switch p {
        case .frames: return make(L("Кадри", "Frames"), (124, 0), (123, 0))
        case .cuts: return make(L("Між склейками", "Edit points"), (125, 0), (126, 0))
        case .zoom: return make(L("Масштаб", "Zoom"), (24, cmd), (27, cmd))
        case .undo: return make(L("Повернути / скасувати", "Redo / undo"), (6, cmd | shift), (6, cmd))
        case .tabs: return make(L("Вкладки", "Tabs"), (48, ctrl), (48, ctrl | shift))
        }
    }

    struct Group { let title: String; let app: String?; let ids: [String] }

    /// Actions the user fills in: a shortcut from the Shortcuts app, an address or a shell command.
    static let textIDs = ["shortcut", "url", "script", "text", "webhook"]

    /// Actions for taps and fans. A group with `app` is offered only when that app is installed.
    static let tapGroups = [
        Group(title: L("Звук і музика", "Sound and music"), app: nil, ids: ["pause", "next", "previous", "mute"]),
        Group(title: L("Екран", "Screen"), app: nil, ids: ["shot.area", "shot.screen", "shot.panel", "lock"]),
        Group(title: L("Вікна", "Windows"), app: nil, ids: ["mission", "windows", "desktop", "space.prev", "space.next", "fullscreen"]),
        Group(title: L("Розкласти вікно", "Tile the window"), app: nil,
              ids: ["win.left", "win.right", "win.top", "win.bottom", "win.topLeft", "win.topRight", "win.bottomLeft",
                    "win.bottomRight", "win.fill", "win.center"]),
        Group(title: L("Програма й браузер", "App and browser"), app: nil,
              ids: ["app.close", "app.minimize", "app.hide", "nav.back", "nav.forward"]),
        Group(title: L("Миша й текст", "Mouse and text"), app: nil,
              ids: ["click.right", "click.middle", "date", "layout", "search"]),
        Group(title: L("Система", "System"), app: nil,
              ids: ["spotlight", "launchpad", "theme", "display.sleep", "screensaver"]),
        Group(title: L("Шепіт", "Shepit"), app: "ua.slava.shepit", ids: ["shepit", "shepit.mode"]),
        Group(title: "Kadr", app: "com.slava.kadr",
              ids: ["kadr", "kadr.window", "kadr.screen", "kadr.video", "kadr.history"]),
        Group(title: "Bufer", app: "com.slava.bufer", ids: ["bufer", "bufer.plain"])]
    static let slideChoices = ["brightness", "volume"]

    private static let titles: [String: String] = [
        "pause": L("Пауза", "Play / pause"), "next": L("Наступний трек", "Next track"),
        "previous": L("Попередній трек", "Previous track"), "mute": L("Без звуку", "Mute"),
        "shot.area": L("Знімок області", "Capture area"), "shot.screen": L("Знімок екрана", "Capture screen"),
        "shot.panel": L("Панель знімків", "Capture panel"), "lock": L("Заблокувати Мак", "Lock the Mac"),
        "mission": L("Усі вікна", "Mission Control"), "windows": L("Вікна програми", "App windows"),
        "desktop": L("Робочий стіл", "Show desktop"),
        "space.prev": L("Попередній стіл", "Previous space"), "space.next": L("Наступний стіл", "Next space"),
        "fullscreen": L("На весь екран", "Full screen window"),
        "spotlight": "Spotlight", "launchpad": L("Усі програми", "Launchpad"),
        "theme": L("Темна / світла тема", "Dark / light mode"), "display.sleep": L("Вимкнути екран", "Turn off display"),
        "screensaver": L("Заставка", "Screen saver"),
        "win.left": L("Ліва половина", "Left half"), "win.right": L("Права половина", "Right half"),
        "win.top": L("Верхня половина", "Top half"), "win.bottom": L("Нижня половина", "Bottom half"),
        "win.fill": L("На весь стіл", "Fill"), "win.center": L("По центру", "Center"),
        "win.topLeft": L("Чверть угорі ліворуч", "Top left quarter"), "win.topRight": L("Чверть угорі праворуч", "Top right quarter"),
        "win.bottomLeft": L("Чверть унизу ліворуч", "Bottom left quarter"),
        "win.bottomRight": L("Чверть унизу праворуч", "Bottom right quarter"),
        "app.close": L("Закрити вікно", "Close window"), "app.minimize": L("Згорнути вікно", "Minimize window"),
        "app.hide": L("Сховати програму", "Hide app"), "nav.back": L("Назад", "Back"), "nav.forward": L("Вперед", "Forward"),
        "click.right": L("Правий клік", "Right click"), "click.middle": L("Середній клік", "Middle click"),
        "date": L("Вставити дату", "Type today's date"), "layout": L("Змінити розкладку", "Switch keyboard layout"),
        "search": L("Знайти виділене в Google", "Search the selection"),
        "shepit": L("Шепіт", "Shepit"), "shepit.mode": L("Режим Шепоту", "Shepit mode"),
        "kadr": L("Знімок", "Capture"), "kadr.window": L("Знімок вікна", "Capture window"),
        "kadr.screen": L("Весь екран", "Full screen"), "kadr.video": L("Запис відео", "Record video"),
        "kadr.history": L("Історія знімків", "Capture history"),
        "bufer": L("Буфер", "Clipboard"), "bufer.plain": L("Без форматування", "Paste plain"),
        "brightness": L("Яскравість", "Brightness"), "volume": L("Гучність", "Volume")]

    private static let symbols: [String: String] = [
        "pause": "playpause.fill", "next": "forward.fill", "previous": "backward.fill", "mute": "speaker.slash.fill",
        "shot.area": "rectangle.dashed", "shot.screen": "display", "shot.panel": "camera.viewfinder", "lock": "lock.fill",
        "mission": "rectangle.3.group.fill", "windows": "macwindow.on.rectangle", "desktop": "menubar.dock.rectangle",
        "shepit": "mic.fill", "shepit.mode": "text.bubble.fill", "kadr": "rectangle.dashed", "kadr.window": "macwindow",
        "kadr.screen": "display", "kadr.video": "record.circle", "kadr.history": "clock.arrow.circlepath",
        "bufer": "doc.on.clipboard.fill", "bufer.plain": "textformat", "brightness": "sun.max.fill",
        "volume": "speaker.wave.2.fill", "key": "command", "step": "arrow.left.arrow.right", "app": "app.fill",
        "fan": "circle.grid.cross.fill", "pair": "arrow.up.arrow.down",
        "space.prev": "rectangle.lefthalf.inset.filled.arrow.left", "space.next": "rectangle.righthalf.inset.filled.arrow.right",
        "fullscreen": "arrow.up.left.and.arrow.down.right", "spotlight": "magnifyingglass",
        "launchpad": "square.grid.3x3.fill", "theme": "circle.lefthalf.filled", "display.sleep": "moon.zzz.fill",
        "screensaver": "sparkles.tv", "shortcut": "square.stack.3d.up.fill", "url": "link", "script": "terminal.fill",
        "file": "doc.fill", "chain": "list.number", "action": "folder.fill", "toggle": "arrow.triangle.2.circlepath",
        "win.left": "rectangle.lefthalf.filled", "win.right": "rectangle.righthalf.filled",
        "win.top": "rectangle.tophalf.filled", "win.bottom": "rectangle.bottomhalf.filled",
        "win.fill": "rectangle.fill", "win.center": "rectangle.center.inset.filled",
        "win.topLeft": "rectangle.inset.topleft.filled", "win.topRight": "rectangle.inset.topright.filled",
        "win.bottomLeft": "rectangle.inset.bottomleft.filled", "win.bottomRight": "rectangle.inset.bottomright.filled",
        "app.close": "xmark.square.fill", "app.minimize": "minus.square.fill", "app.hide": "eye.slash.fill",
        "nav.back": "chevron.left", "nav.forward": "chevron.right",
        "click.right": "cursorarrow.click.2", "click.middle": "computermouse.fill", "date": "calendar",
        "layout": "globe", "search": "magnifyingglass.circle.fill", "text": "text.cursor",
        "webhook": "antenna.radiowaves.left.and.right"]

    /// SF Symbol name.
    var symbol: String { Self.symbols[id] ?? "minus" }

    var title: String {
        switch id {
        case "fan": return name ?? L("Віяло", "Fan")
        case "pair": return (items ?? []).filter { $0.id != "none" }.map(\.title).joined(separator: " / ")
        case "app": return ((path ?? "") as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        case "file": return ((path ?? "") as NSString).lastPathComponent
        case "action": return (((path ?? "") as NSString).lastPathComponent as NSString).deletingPathExtension
        case "chain":
            if let name = name { return name }
            let steps = (items ?? []).filter { $0.id != "none" }
            return steps.isEmpty ? L("Ланцюжок дій", "Chain of actions") : steps.map(\.title).joined(separator: " → ")
        case "toggle":
            if let name = name { return name }
            let steps = (items ?? []).filter { $0.id != "none" }
            return steps.isEmpty ? L("Перемикач", "Toggle") : steps.map(\.title).joined(separator: " ⇄ ")
        case "shortcut", "script", "text": return name ?? Self.short(text) ?? L("Нічого", "Nothing")
        case "url", "webhook": return name ?? Self.short(URL(string: text ?? "")?.host ?? text) ?? L("Нічого", "Nothing")
        case "key": return name ?? keys.first?.label ?? L("Клавіші", "Keys")
        case "step": return name ?? keys.map(\.label).joined(separator: " / ")
        default: return Self.titles[id] ?? L("Нічого", "Nothing")
        }
    }

    private static func short(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s.count > 28 ? String(s.prefix(27)) + "…" : s
    }

    var isCapture: Bool {
        if id == "chain" { return items?.contains { $0.isCapture } == true }
        return id.hasPrefix("shot.") || ["kadr", "kadr.window", "kadr.screen", "kadr.video"].contains(id)
    }

    /// How many terminal commands, scripts and files are inside: what to warn about before taking over someone's settings.
    var programs: Int {
        (["script", "action", "file", "app", "shortcut", "webhook"].contains(id) ? 1 : 0) + (items ?? []).reduce(0) { $0 + $1.programs }
    }

    var needsAccessibility: Bool {
        if id == "fan" || id == "pair" || id == "chain" || id == "toggle" { return items?.contains { $0.needsAccessibility } == true }
        return !["none", "mute", "brightness", "volume", "app", "file", "mission", "windows", "desktop", "launchpad", "theme",
                 "display.sleep", "screensaver", "shortcut", "url", "script", "action", "webhook"].contains(id)
    }

    /// Aimed at the app in front, not at the system: useless when macOS does not let us control that app.
    var targetsFrontApp: Bool {
        if id == "fan" || id == "pair" || id == "chain" || id == "toggle" { return items?.contains { $0.targetsFrontApp } == true }
        return ["key", "step", "fullscreen", "date", "text", "search"].contains(id)
            || ["win.", "app.", "nav.", "click."].contains { id.hasPrefix($0) }
    }
}

extension Side {
    /// The two directions of a swipe along this edge: forward (up, right), then back.
    var directions: [(arrow: String, name: String)] {
        isVertical ? [("↑", L("Вгору", "Up")), ("↓", L("Вниз", "Down"))]
                   : [("→", L("Праворуч", "Right")), ("←", L("Ліворуч", "Left"))]
    }
}

enum Slot: String, CaseIterable {
    case tapTL, tapTR, tapBL, tapBR, holdTL, holdTR, holdBL, holdBR, edgeLeft, edgeRight, edgeTop, edgeBottom
    case doubleTL, doubleTR, doubleBL, doubleBR
    case midLeft, midRight, midTop, midBottom     // a tap in the middle third of an edge

    static func tap(_ c: Corner) -> Slot {
        switch c { case .topLeft: return .tapTL; case .topRight: return .tapTR
                   case .bottomLeft: return .tapBL; case .bottomRight: return .tapBR }
    }
    static func double(_ c: Corner) -> Slot {
        switch c { case .topLeft: return .doubleTL; case .topRight: return .doubleTR
                   case .bottomLeft: return .doubleBL; case .bottomRight: return .doubleBR }
    }
    static func hold(_ c: Corner) -> Slot {
        switch c { case .topLeft: return .holdTL; case .topRight: return .holdTR
                   case .bottomLeft: return .holdBL; case .bottomRight: return .holdBR }
    }
    static func mid(_ s: Side) -> Slot {
        switch s { case .left: return .midLeft; case .right: return .midRight
                   case .top: return .midTop; case .bottom: return .midBottom }
    }
    static func edge(_ s: Side) -> Slot {
        switch s { case .left: return .edgeLeft; case .right: return .edgeRight
                   case .top: return .edgeTop; case .bottom: return .edgeBottom }
    }
}

/// A mode: its id is the bundle identifier of the app it switches on for.
struct Profile: Codable, Equatable {
    var id: String
    var name: String
    var slots: [String: Assignment]   // only what differs from the default mode

    var title: String { id == Setup.defaultID ? L("Звичайний", "Default") : name }
}

struct Setup: Codable, Equatable {
    static let defaultID = "default"
    static let resolveID = "com.blackmagic-design.DaVinciResolve"

    var profiles: [Profile]
    var pinned: String?

    /// What a new user gets: one mode, and nothing that depends on other apps.
    static func factory() -> Setup {
        func a(_ id: String) -> Assignment { Assignment(id: id) }
        let slots: [Slot: Assignment] = [
            .edgeLeft: a("brightness"), .edgeRight: a("volume"),
            .tapTL: a("pause"), .tapTR: a("mute"),
            .holdTL: .fan(["pause", "next", "previous", "mute"].map(a), L("Музика", "Music")),
            .holdTR: .fan(["shot.area", "shot.screen", "shot.panel", "lock"].map(a), L("Екран", "Screen")),
            .holdBL: .fan(["mission", "windows", "desktop"].map(a), L("Вікна", "Windows")),
            .holdBR: .fan([Assignment(id: "app", path: "/System/Library/CoreServices/Finder.app"),
                           Assignment(id: "app", path: "/Applications/Safari.app"),
                           Assignment(id: "app", path: "/System/Applications/Notes.app"),
                           Assignment(id: "app", path: "/System/Applications/System Settings.app")], L("Програми", "Apps"))]
        return Setup(profiles: [Profile(id: defaultID, name: "Default", slots: raw(slots))])
    }

    private static func raw(_ slots: [Slot: Assignment]) -> [String: Assignment] {
        Dictionary(uniqueKeysWithValues: slots.map { ($0.key.rawValue, $0.value) })
    }

    static func factoryFan(_ slot: Slot) -> Assignment? { factory().profiles[0].slots[slot.rawValue] }

    /// The mode created when the user adds an app. It starts empty and follows the default mode,
    /// except for apps we know the shortcuts of.
    static func newProfile(id: String, name: String) -> Profile {
        id == resolveID ? resolveProfile(id: id) : Profile(id: id, name: name, slots: [:])
    }

    /// DaVinci Resolve with its default keyboard layout.
    static func resolveProfile(id: String) -> Profile {
        let cmd = Shortcut.command, shift = Shortcut.shift
        return Profile(id: id, name: "DaVinci Resolve", slots: raw([
            .edgeLeft: .step(.zoom), .edgeTop: .step(.frames), .edgeBottom: .step(.cuts),
            .tapTR: .key(11, cmd, L("Розрізати", "Split")), .tapBL: .key(6, cmd, L("Скасувати", "Undo")),
            .tapBR: .key(49, 0, L("Пуск / стоп", "Play / stop")),
            .holdTR: .fan([.key(46, 0, L("Маркер", "Marker")), .key(34, 0, L("Мітка In", "Mark In")),
                           .key(31, 0, L("Мітка Out", "Mark Out")), .key(51, shift, L("Видалити зі зсувом", "Ripple delete")),
                           .key(6, shift, L("Увесь таймлайн", "Fit timeline"))], L("Мітки", "Marks")),
            .holdBL: .fan([.key(6, cmd, L("Скасувати", "Undo")), .key(6, cmd | shift, L("Повернути", "Redo")),
                           .key(11, 0, L("Лезо", "Blade")), .key(0, 0, L("Вибір", "Select")),
                           .key(45, 0, L("Прилипання", "Snapping"))], L("Монтаж", "Edit")),
            .holdBR: .fan([.key(49, 0, L("Пуск / стоп", "Play / stop")), .key(38, 0, L("Назад (J)", "Back (J)")),
                           .key(40, 0, L("Стоп (K)", "Stop (K)")), .key(37, 0, L("Вперед (L)", "Forward (L)")),
                           .key(3, cmd, L("Кінозал", "Full screen"))], L("Перегляд", "Playback"))]))
    }

    func profile(_ id: String) -> Profile? { profiles.first { $0.id == id } }

    func resolve(_ slot: Slot, in id: String) -> Assignment {
        profile(id)?.slots[slot.rawValue] ?? profile(Self.defaultID)?.slots[slot.rawValue] ?? .none
    }

    /// Settings from a file: the default mode must be there, or nothing could be edited.
    var isUsable: Bool { profile(Self.defaultID) != nil }

    var programs: Int { profiles.reduce(0) { $0 + $1.slots.values.reduce(0) { $0 + $1.programs } } }

    func isOwn(_ slot: Slot, in id: String) -> Bool { profile(id)?.slots[slot.rawValue] != nil }

    /// nil removes the mode's own choice, so it follows the default mode again.
    mutating func set(_ a: Assignment?, for slot: Slot, in id: String) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].slots[slot.rawValue] = a
    }

    mutating func add(_ p: Profile) {
        if profile(p.id) == nil { profiles.append(p) }
    }

    mutating func remove(_ id: String) {
        guard id != Self.defaultID else { return }
        profiles.removeAll { $0.id == id }
        if pinned == id { pinned = nil }
    }

    func profileID(for bundleID: String?) -> String {
        if let p = pinned, profile(p) != nil { return p }
        if let b = bundleID, profile(b) != nil { return b }
        return Self.defaultID
    }
}
