// Saved settings.
import Cocoa

final class Store {
    static let shared = Store()
    static let testSuite = "com.slava.dotork.selftest"
    // Checks and screenshots work on a throwaway set of settings.
    static let isThrowaway = !Set(CommandLine.arguments).isDisjoint(with: ["--selftest", "--snapshot", "--demo"])
    private let d = Store.isThrowaway ? UserDefaults(suiteName: Store.testSuite)! : .standard

    private(set) lazy var setup: Setup = load()

    func edit(_ change: (inout Setup) -> Void) {
        change(&setup)
        d.set(try? JSONEncoder().encode(setup), forKey: "setup")
    }

    private func load() -> Setup {
        guard let data = d.data(forKey: "setup"), let saved = try? JSONDecoder().decode(Setup.self, from: data) else {
            return Setup.factory()
        }
        return saved
    }

    private func flag(_ key: String) -> Bool { d.object(forKey: key) == nil ? true : d.bool(forKey: key) }

    var enabled: Bool { get { flag("enabled") } set { d.set(newValue, forKey: "enabled") } }
    var fanOnPress: Bool { get { flag("fanOnPress") } set { d.set(newValue, forKey: "fanOnPress") } }
    var haptics: Bool { get { flag("haptics") } set { d.set(newValue, forKey: "haptics") } }
    /// Trying gestures out: the light shows what would run, nothing runs. Not saved; off when the window closes.
    var rehearsal = false

    var zoneScale: Float {
        get { d.object(forKey: "zoneScale") == nil ? 1 : d.float(forKey: "zoneScale") }
        set { d.set(newValue, forKey: "zoneScale") }
    }

    var speed: Float {
        get { d.object(forKey: "speed") == nil ? 0.9 : d.float(forKey: "speed") }
        set { d.set(newValue, forKey: "speed") }
    }
}
