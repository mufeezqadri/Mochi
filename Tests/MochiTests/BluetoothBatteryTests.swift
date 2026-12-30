import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Mochi

@Suite struct BluetoothBatteryValueTests {
    @Test func bothBudsShowEachSide() {
        let b = BluetoothBattery(left: 80, right: 60)
        #expect(b.summaryText == "L 80% · R 60%")
        #expect(b.lowest == 60)
        #expect(!b.isEmpty)
    }

    @Test func closeBudsMerge() {
        #expect(BluetoothBattery(left: 80, right: 75).summaryText == "75%")
        #expect(BluetoothBattery(left: 80, right: 81).summaryText == "80%")
    }

    @Test func singleBattery() {
        let b = BluetoothBattery(single: 85)
        #expect(b.summaryText == "85%")
        #expect(b.lowest == 85)
    }

    @Test func caseAloneIsNotTheHeadphones() {
        let b = BluetoothBattery(case: 50)
        #expect(b.isEmpty)
        #expect(b.lowest == nil)
        #expect(b.summaryText == nil)
    }

    @Test func zerosAndOutOfRangeAreUnknown() {
        let b = BluetoothBattery(left: 0, right: 70, case: 0, single: 120)
        #expect(b.left == nil && b.case == nil && b.single == nil)
        #expect(b.summaryText == "R 70%")
        #expect(BluetoothBattery(left: 0, right: 0, case: 0, single: 0).isEmpty)
        #expect(BluetoothBattery().isEmpty)
    }

    static let profilerFixture = """
    {"SPBluetoothDataType": [{"device_connected": [
      {"Pods": {"device_address": "AA:BB:CC:DD:EE:FF", "device_batteryLevelLeft": "80%",
                "device_batteryLevelRight": "70%", "device_batteryLevelCase": "55%"}},
      {"Speaker": {"device_address": "11:22:33:44:55:66", "device_batteryLevelMain": "90%"}},
      {"Quiet": {"device_address": "00:00:00:00:00:01"}}
    ], "device_not_connected": [
      {"Old": {"device_address": "99:99:99:99:99:99", "device_batteryLevelMain": "10%"}}
    ]}]}
    """

    @Test func parsesSystemProfiler() {
        let data = Data(Self.profilerFixture.utf8)
        let pods = BluetoothBattery.parse(systemProfiler: data, name: "Pods", address: nil)
        #expect(pods == BluetoothBattery(left: 80, right: 70, case: 55))
        // Matched by address even when the name differs.
        let byAddress = BluetoothBattery.parse(systemProfiler: data, name: "Renamed", address: "11-22-33-44-55-66")
        #expect(byAddress == BluetoothBattery(single: 90))
        #expect(BluetoothBattery.parse(systemProfiler: data, name: "Quiet", address: nil) == nil)
        #expect(BluetoothBattery.parse(systemProfiler: data, name: "Old", address: nil) == nil)
        #expect(BluetoothBattery.parse(systemProfiler: Data("nope".utf8), name: "Pods", address: nil) == nil)
    }
}

/// Replies from a script, one per read; counts the reads.
/// A one-shot flag the model flips from its battery task.
private final class FinishedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

private final class FakeReader: BluetoothBatteryReading, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [BluetoothBattery?]
    private let delay: Duration
    private(set) var reads = 0
    private(set) var slowFlags: [Bool] = []

    init(_ replies: [BluetoothBattery?], delay: Duration = .zero) {
        self.replies = replies
        self.delay = delay
    }

    func read(name: String, address: String, allowSlow: Bool) async -> BluetoothBattery? {
        try? await Task.sleep(for: delay)
        return lock.withLock {
            reads += 1
            slowFlags.append(allowSlow)
            return replies.isEmpty ? nil : replies.removeFirst()
        }
    }
}

@MainActor
@Suite struct BluetoothBatteryModelTests {
    private let scratch = ScratchDefaults()
    private let device = BluetoothService.Device(name: "Pods", address: "AA:BB", symbolName: "airpods")

    private func makeModel(_ reader: FakeReader) -> NotchViewModel {
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.batteryReader = reader
        model.batteryRetryInterval = .milliseconds(20)
        model.peekHoldOverride = 60
        return model
    }

    /// The shared, generous wait (returns as soon as the condition holds).
    private func wait(until condition: @MainActor () -> Bool) async {
        await waitUntil(condition)
    }

    private func battery(of model: NotchViewModel) -> BluetoothBattery? {
        if case .device(_, _, _, let b)? = model.transientActivity { return b }
        return nil
    }

    @Test func connectShowsThePeekThenFillsInTheBattery() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([BluetoothBattery(left: 80, right: 60)], delay: .milliseconds(30))
        let model = makeModel(reader)
        model.deviceConnected(device)
        #expect(model.transientActivity == .device(name: "Pods", symbol: "airpods", connected: true))
        await wait { battery(of: model) != nil }
        #expect(model.transientActivity == .device(name: "Pods", symbol: "airpods", connected: true,
                                                   battery: BluetoothBattery(left: 80, right: 60)))
    }

    @Test func emptyReadsRetryThreeTimesThenStop() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([nil, BluetoothBattery(case: 40), BluetoothBattery(), BluetoothBattery(single: 50)])
        let model = makeModel(reader)
        let finished = FinishedFlag()
        model.onBatteryReadingFinished = { finished.set() }
        model.deviceConnected(device)
        // The model signals when the retry loop ends, so no fixed sleep is
        // involved: after that signal the counts below cannot change.
        #expect(await waitUntil(timeout: 10) { finished.isSet })
        #expect(reader.reads == 3)
        #expect(reader.slowFlags == [false, false, true])
        #expect(battery(of: model) == nil)
        #expect(model.transientActivity == .device(name: "Pods", symbol: "airpods", connected: true))
    }

    @Test func disconnectNeverShowsBatteryAndStopsReading() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([BluetoothBattery(single: 50)], delay: .milliseconds(60))
        let model = makeModel(reader)
        model.deviceConnected(device)
        model.deviceDisconnected(device)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(model.transientActivity == .device(name: "Pods", symbol: "airpods", connected: false))
    }

    @Test func aLateBatteryDoesNotOverrideAHigherPriorityPeek() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([BluetoothBattery(single: 50)], delay: .milliseconds(60))
        let model = makeModel(reader)
        model.deviceConnected(device)
        model.pulse(.lowBattery(5))
        try? await Task.sleep(for: .milliseconds(250))
        #expect(model.transientActivity == .lowBattery(5))
    }

    /// The Battery widget lists connected devices' levels: kept even when
    /// another peek took over, dropped on disconnect.
    @Test func connectedDevicesKeepTheirLevelsForTheBatteryWidget() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([BluetoothBattery(left: 80, right: 60)], delay: .milliseconds(30))
        let model = makeModel(reader)
        model.deviceConnected(device)
        model.pulse(.lowBattery(5))
        await wait { !model.deviceBatteries.isEmpty }
        #expect(model.deviceBatteries == [DeviceBattery(name: "Pods", address: "AA:BB", symbolName: "airpods",
                                                        battery: BluetoothBattery(left: 80, right: 60))])
        model.deviceDisconnected(device)
        #expect(model.deviceBatteries.isEmpty)
    }

    @Test func aNewConnectionRestartsTheReads() async {
        defer { scratch.tearDown() }
        let reader = FakeReader([BluetoothBattery(single: 70)])
        let model = makeModel(reader)
        let other = BluetoothService.Device(name: "Buds", address: "CC:DD", symbolName: "headphones")
        model.deviceConnected(device)
        model.deviceConnected(other)
        await wait { battery(of: model) != nil }
        #expect(model.transientActivity == .device(name: "Buds", symbol: "headphones", connected: true,
                                                   battery: BluetoothBattery(single: 70)))
    }
}

@MainActor
@Suite struct BluetoothBatteryRenderTests {
    @Test func batterySummaryIsVisibleInTheCollapsedIsland() throws {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: 32)
        model.pulse(.device(name: "Pods", symbol: "airpods", connected: true, battery: BluetoothBattery(left: 80, right: 60)))

        let size = model.collapsedSize
        let renderer = ImageRenderer(content: NotchView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))

        // Lit pixels in the trailing wing, where the name and the levels sit.
        var lit = 0
        for x in stride(from: bitmap.pixelsWide / 2, to: bitmap.pixelsWide, by: 1) {
            for y in 0..<bitmap.pixelsHigh {
                if let c = bitmap.colorAt(x: x, y: y), c.alphaComponent > 0.5, c.brightnessComponent > 0.3 { lit += 1 }
            }
        }
        #expect(lit > 40)
    }

    @Test func summaryReplacesConnectedCaption() {
        let accent = Theme.daylight(at: .now)
        func width(_ b: BluetoothBattery?) -> CGFloat {
            NSHostingView(rootView: DevicePeekName(name: "Pods", connected: true, battery: b, accent: accent)
                .environment(\.wingHeight, 32)).fittingSize.width
        }
        #expect(width(BluetoothBattery(left: 80, right: 60)) <= 74)
        #expect(width(BluetoothBattery(single: 90)) <= 74)
    }
}
