import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut via Carbon's `RegisterEventHotKey`.
///
/// Unlike a global `NSEvent` key monitor this needs no Accessibility or Input
/// Monitoring permission, and it swallows the keystroke so the frontmost app
/// doesn't also receive it. It reports the key coming back up too (for
/// hold-to-talk). Default: ⌥⌘N.
@MainActor
final class HotKey {
    /// Virtual key code (`kVK_*`) and Carbon modifier mask (`cmdKey | optionKey`…).
    private(set) var keyCode: UInt32
    private(set) var modifiers: UInt32
    /// The key's printed name, for a menu equivalent ("N", "Space").
    private(set) var keyName: String
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32

    private static var nextID: UInt32 = 1
    private static var registry: [UInt32: HotKey] = [:]
    private static var sharedHandler: EventHandlerRef?

    /// ⌥⌘N
    static func toggleNotch() -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(cmdKey | optionKey), keyName: "N")
    }

    init(keyCode: UInt32, modifiers: UInt32, keyName: String = "") {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
        self.id = Self.nextID
        Self.nextID += 1
    }

    /// Registers the shortcut. Returns false if another app already owns it.
    @discardableResult
    func register() -> Bool {
        guard hotKeyRef == nil else { return true }
        Self.installHandlerIfNeeded()
        let hotKeyID = EventHotKeyID(signature: OSType(0x4E_4F_54_43) /* 'NOTC' */, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        hotKeyRef = ref
        Self.registry[id] = self
        return true
    }

    /// Moves the shortcut to another key and registers it. Returns false
    /// (and goes back to the old key) if the new one is taken.
    @discardableResult
    func change(keyCode: UInt32, modifiers: UInt32, keyName: String? = nil) -> Bool {
        let old = (self.keyCode, self.modifiers, self.keyName)
        unregister()
        self.keyCode = keyCode
        self.modifiers = modifiers
        if let keyName { self.keyName = keyName }
        if register() { return true }
        (self.keyCode, self.modifiers, self.keyName) = old
        register()
        return false
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        Self.registry[id] = nil
    }

    /// Menu-friendly rendering of the shortcut, for `NSMenuItem`.
    var keyEquivalent: String { keyName.lowercased() }
    var keyEquivalentModifierMask: NSEvent.ModifierFlags { Self.modifierFlags(modifiers) }

    /// AppKit modifier flags for a Carbon modifier mask.
    nonisolated static func modifierFlags(_ modifiers: UInt32) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return flags
    }

    // MARK: Carbon plumbing

    private static func installHandlerIfNeeded() {
        guard sharedHandler == nil else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        var handler: EventHandlerRef?
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return status }
            let id = hotKeyID.id
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            // Carbon dispatches application-target events on the main thread.
            MainActor.assumeIsolated {
                let hotKey = HotKey.registry[id]
                released ? hotKey?.onRelease?() : hotKey?.onPress?()
            }
            return noErr
        }, specs.count, &specs, nil, &handler)
        sharedHandler = handler
    }
}
