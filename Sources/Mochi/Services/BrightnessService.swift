import CoreGraphics
import Foundation
import IOKit

/// Built-in display and keyboard-backlight brightness, polled while started.
/// macOS posts no public notification for either, so the levels are read
/// every 0.2s and a change is reported when a level moves. The reads use
/// private frameworks (DisplayServices, CoreBrightness) looked up at run
/// time: if a future macOS removes them, the level reads as unavailable and
/// nothing fires.
@MainActor
@Observable
final class BrightnessService {
    enum Kind: Sendable { case display, keyboard }

    /// Last known levels, 0...1 (nil when unreadable).
    private(set) var displayLevel: Double?
    private(set) var keyboardLevel: Double?

    /// Fired when a level moves (never for the first reading). Always on the main actor.
    @ObservationIgnored var onChange: ((_ kind: Kind, _ level: Double) -> Void)?

    /// A level must move by more than this to count as a change.
    nonisolated static let threshold = 0.005
    nonisolated static let interval: TimeInterval = 0.2

    @ObservationIgnored private let readDisplay: () -> Double?
    @ObservationIgnored private let readKeyboard: () -> Double?
    @ObservationIgnored private var timer: Timer?
    /// The level last reported (or first seen): jitter is measured against it.
    @ObservationIgnored private var baseDisplay: Double?
    @ObservationIgnored private var baseKeyboard: Double?

    init(readDisplay: @escaping () -> Double? = SystemBrightness.display,
         readKeyboard: @escaping () -> Double? = SystemBrightness.keyboard) {
        self.readDisplay = readDisplay
        self.readKeyboard = readKeyboard
    }

    var isDisplayAvailable: Bool { readDisplay() != nil }
    var isKeyboardAvailable: Bool { readKeyboard() != nil }
    var isAvailable: Bool { isDisplayAvailable || isKeyboardAvailable }
    var isPolling: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        baseDisplay = nil
        baseKeyboard = nil
        poll() // the baseline: never reported
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// One reading of both levels; reports those that moved.
    func poll() {
        if let level = readDisplay() {
            displayLevel = level
            if let moved = Self.moved(level, from: baseDisplay) {
                baseDisplay = level
                if moved { onChange?(.display, level) }
            }
        }
        if let level = readKeyboard() {
            keyboardLevel = level
            if let moved = Self.moved(level, from: baseKeyboard) {
                baseKeyboard = level
                if moved { onChange?(.keyboard, level) }
            }
        }
    }

    /// nil: nothing to update (no baseline change); otherwise whether to report.
    /// The first reading sets the baseline silently.
    private static func moved(_ level: Double, from base: Double?) -> Bool? {
        guard let base else { return false }
        return abs(level - base) > threshold ? true : nil
    }

    // MARK: Glyphs

    /// Sun glyph for the display: smaller below a third.
    nonisolated static func displaySymbol(level: Double) -> String {
        level < 0.34 ? "sun.min.fill" : "sun.max.fill"
    }

    /// Keyboard-backlight glyph: dimmer below a third.
    nonisolated static func keyboardSymbol(level: Double) -> String {
        level < 0.34 ? "light.min" : "light.max"
    }
}

/// The real readers. Each returns nil when the hardware or the private API is missing.
enum SystemBrightness {
    // MARK: Display

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private static let getBrightness: GetBrightness? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    static func builtInDisplayID() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func display() -> Double? {
        guard let id = builtInDisplayID() else { return nil }
        if let getBrightness {
            var value: Float = 0
            if getBrightness(id, &value) == 0 { return Double(min(max(value, 0), 1)) }
        }
        return ioKitDisplay()
    }

    /// Fallback through the IODisplayConnect service.
    private static func ioKitDisplay() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
            var value: Float = 0
            if IODisplayGetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, &value) == kIOReturnSuccess {
                return Double(min(max(value, 0), 1))
            }
        }
        return nil
    }

    // MARK: Keyboard

    private final class KeyboardClient: @unchecked Sendable {
        let object: NSObject
        let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
        let brightness = NSSelectorFromString("brightnessForKeyboard:")

        init?() {
            _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
            guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
            let instance = cls.init()
            guard instance.responds(to: ids), instance.responds(to: brightness) else { return nil }
            object = instance
        }

        func read() -> Double? {
            guard let raw = object.perform(ids)?.takeRetainedValue(),
                  let list = raw as? [NSNumber], let first = list.first else { return nil }
            typealias Fn = @convention(c) (AnyObject, Selector, UInt64) -> Float
            let fn = unsafeBitCast(object.method(for: brightness), to: Fn.self)
            let value = fn(object, brightness, first.uint64Value)
            guard value.isFinite else { return nil }
            return Double(min(max(value, 0), 1))
        }
    }

    private static let keyboardClient = KeyboardClient()

    static func keyboard() -> Double? { keyboardClient?.read() }
}
