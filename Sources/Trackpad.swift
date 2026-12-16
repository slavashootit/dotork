// Raw touches from the private MultitouchSupport framework, and hot-plugging of trackpads.
import Cocoa
import IOKit

enum Trackpad {
    typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    typealias Register = @convention(c) (UnsafeMutableRawPointer?, Callback) -> Void
    typealias Start = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
    typealias Stop = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias GetFamily = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>) -> Int32

    static let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    static var onFrame: (([Touch], Double) -> Void)?
    private static var devices: [UnsafeMutableRawPointer] = []
    private static var list: CFArray?
    private static var port: IONotificationPortRef?
    private static var iterators: [io_iterator_t] = []
    private static var pending: DispatchWorkItem?
    private static let magicMouseFamilies: Set<Int32> = [112, 113]

    private static func sym<T>(_ name: String, _ type: T.Type) -> T? {
        guard let h = handle, let s = dlsym(h, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }

    // One touch record is 96 bytes.
    private static let callback: Callback = { _, data, count, timestamp, _ in
        var touches: [Touch] = []
        if let data = data, count > 0 {
            for i in 0..<Int(count) {
                let p = data + i * 96
                touches.append(Touch(id: p.load(fromByteOffset: 16, as: Int32.self),
                                     state: p.load(fromByteOffset: 20, as: Int32.self),
                                     x: p.load(fromByteOffset: 32, as: Float.self),
                                     y: p.load(fromByteOffset: 36, as: Float.self)))
            }
        }
        DispatchQueue.main.async { Trackpad.onFrame?(touches, timestamp) }
        return 0
    }

    @discardableResult
    static func start() -> Bool {
        guard let create = sym("MTDeviceCreateList", CreateList.self),
              let register = sym("MTRegisterContactFrameCallback", Register.self),
              let startDevice = sym("MTDeviceStart", Start.self) else { return false }
        stop()
        guard let found = create()?.takeRetainedValue() else { return true }
        list = found
        for i in 0..<CFArrayGetCount(found) {
            guard let d = CFArrayGetValueAtIndex(found, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: d)
            var family: Int32 = 0
            if let get = sym("MTDeviceGetFamilyID", GetFamily.self), get(device, &family) == 0,
               magicMouseFamilies.contains(family) { continue }
            register(device, callback)
            startDevice(device, 0)
            devices.append(device)
        }
        return true
    }

    static func stop() {
        let unregister = sym("MTUnregisterContactFrameCallback", Register.self)
        let stopDevice = sym("MTDeviceStop", Stop.self)
        for d in devices { unregister?(d, callback); stopDevice?(d) }
        devices = []
        list = nil
    }

    /// Reconnect after sleep and when a Magic Trackpad appears.
    static func watch() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { _ in restartSoon(2) }
        guard port == nil, let p = IONotificationPortCreate(0) else { return }
        port = p
        IONotificationPortSetDispatchQueue(p, .main)
        let changed: IOServiceMatchingCallback = { _, iterator in
            Trackpad.drain(iterator)
            Trackpad.restartSoon(1)
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(p, type, IOServiceMatching("AppleMultitouchDevice"),
                                                changed, nil, &it) == KERN_SUCCESS {
                drain(it)
                iterators.append(it)
            }
        }
    }

    private static func drain(_ it: io_iterator_t) {
        var obj = IOIteratorNext(it)
        while obj != 0 { IOObjectRelease(obj); obj = IOIteratorNext(it) }
    }

    private static func restartSoon(_ delay: Double) {
        pending?.cancel()
        let work = DispatchWorkItem { start() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
