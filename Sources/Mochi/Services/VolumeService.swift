import CoreAudio
import Foundation

/// Default-output-device volume and mute, observed through CoreAudio property listeners.
/// No permission needed, and no polling: the system pushes changes. Follows default-device switches.
@MainActor
@Observable
final class VolumeService {
    /// Output level, 0...1.
    private(set) var level: Double = 0
    private(set) var muted = false
    private(set) var deviceName = ""

    /// Fired on user-driven changes (not on the initial read). Always on the main actor.
    @ObservationIgnored var onChange: ((_ level: Double, _ muted: Bool) -> Void)?

    /// What the UI should show: 0 when muted.
    var effectiveLevel: Double { muted ? 0 : level }

    var symbolName: String { Self.symbol(level: level, muted: muted) }

    /// Speaker glyph for a level (0...1): slashed when muted or silent, then 1–3 waves.
    nonisolated static func symbol(level: Double, muted: Bool) -> String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        switch level {
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    /// Whether a fresh read differs enough from the last one to report.
    nonisolated static func isChange(from old: (level: Double, muted: Bool), to new: (level: Double, muted: Bool)) -> Bool {
        abs(new.level - old.level) > 0.0005 || new.muted != old.muted
    }

    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var started = false
    @ObservationIgnored private var systemBlock: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var deviceBlock: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var deviceSelectors: [AudioObjectPropertyAddress] = []

    // 'vmvc': kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    private static let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663

    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    func start() {
        guard !started else { return }
        started = true

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachToDefaultDevice(notify: false) }
        }
        systemBlock = block
        var addr = Self.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        attachToDefaultDevice(notify: false)
    }

    func stop() {
        guard started else { return }
        started = false
        if let block = systemBlock {
            var addr = Self.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        }
        systemBlock = nil
        detachFromDevice()
    }

    // MARK: Device

    private func attachToDefaultDevice(notify: Bool) {
        detachFromDevice()
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = Self.defaultOutputAddress
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        guard status == noErr, id != kAudioObjectUnknown else { return }
        device = id
        deviceName = Self.readName(id)

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh(notify: true) }
        }
        deviceBlock = block
        // Volume and mute can live on the main element or on per-channel elements.
        var watched: [AudioObjectPropertyAddress] = []
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            for selector in [Self.virtualMainVolume, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
                var a = AudioObjectPropertyAddress(mSelector: selector,
                                                   mScope: kAudioDevicePropertyScopeOutput,
                                                   mElement: element)
                if AudioObjectHasProperty(id, &a) {
                    AudioObjectAddPropertyListenerBlock(id, &a, .main, block)
                    watched.append(a)
                }
            }
        }
        deviceSelectors = watched
        refresh(notify: notify)
    }

    private func detachFromDevice() {
        if let block = deviceBlock, device != kAudioObjectUnknown {
            for var a in deviceSelectors {
                AudioObjectRemovePropertyListenerBlock(device, &a, .main, block)
            }
        }
        deviceBlock = nil
        deviceSelectors = []
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func refresh(notify: Bool) {
        guard device != kAudioObjectUnknown else { return }
        let newLevel = Self.readLevel(device) ?? level
        let newMuted = Self.readMute(device) ?? false
        let changed = Self.isChange(from: (level, muted), to: (newLevel, newMuted))
        level = newLevel
        muted = newMuted
        if notify, changed { onChange?(newLevel, newMuted) }
    }

    // MARK: Reads

    private static func readLevel(_ id: AudioObjectID) -> Double? {
        for selector in [virtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            var a = AudioObjectPropertyAddress(mSelector: selector,
                                               mScope: kAudioDevicePropertyScopeOutput,
                                               mElement: kAudioObjectPropertyElementMain)
            if AudioObjectHasProperty(id, &a) {
                var v: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr { return Double(min(max(v, 0), 1)) }
            }
        }
        // Per-channel fallback: average channels 1 and 2.
        var values: [Float32] = []
        for ch: UInt32 in [1, 2] {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                               mScope: kAudioDevicePropertyScopeOutput, mElement: ch)
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr {
                values.append(v)
            }
        }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +) / Float32(values.count))
    }

    private static func readMute(_ id: AudioObjectID) -> Bool? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                           mScope: kAudioDevicePropertyScopeOutput,
                                           mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v != 0
    }

    private static func readName(_ id: AudioObjectID) -> String {
        var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                           mScope: kAudioObjectPropertyScopeGlobal,
                                           mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name) == noErr, let name else { return "" }
        return name.takeRetainedValue() as String
    }
}
