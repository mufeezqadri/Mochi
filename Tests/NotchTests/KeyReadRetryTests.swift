import Foundation
import Testing
@testable import Notch

/// A store whose first read fails (a cancelled Keychain prompt), then works.
private final class FlakySecretStore: SecretStore, @unchecked Sendable {
    private var failuresLeft: Int
    private let value: String?
    private(set) var reads = 0

    init(failures: Int, value: String?) {
        failuresLeft = failures
        self.value = value
    }

    struct Denied: Error {}

    func read() throws -> String? {
        reads += 1
        if failuresLeft > 0 {
            failuresLeft -= 1
            throw Denied()
        }
        return value
    }

    func write(_ value: String?) -> Bool { true }
}

@Suite("Gemini key read retry")
@MainActor
struct KeyReadRetryTests {
    @Test("A failed read isn't remembered as 'no key'")
    func retriesAfterFailure() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let store = FlakySecretStore(failures: 1, value: "abcd1234")
        let settings = PillSettings(defaults: scratch.defaults, secrets: store)
        #expect(settings.geminiKey == nil)
        #expect(settings.geminiKey == "abcd1234")
        #expect(store.reads == 2)
    }

    @Test("A read that finds nothing is remembered (no repeated Keychain reads)")
    func remembersMissingKey() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }
        let store = FlakySecretStore(failures: 0, value: nil)
        let settings = PillSettings(defaults: scratch.defaults, secrets: store)
        #expect(settings.geminiKey == nil)
        #expect(settings.geminiKey == nil)
        #expect(store.reads == 1)
    }
}
