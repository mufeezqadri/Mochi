import Foundation
import Testing
@testable import FreeFlow

@Suite("Dictation provider boundaries")
struct LocalProcessingTests {
    enum TestError: Error { case cloudCalled, localFailed }

    actor CloudProbe {
        private(set) var calls = 0
        func called() { calls += 1 }
    }

    actor TextProbe {
        private(set) var requests: [(instructions: String, prompt: String)] = []
        private var result: Result<String, Error> = .success("Clean text.")

        func setResult(_ result: Result<String, Error>) { self.result = result }

        func call(instructions: String, prompt: String) async throws -> String {
            requests.append((instructions, prompt))
            return try result.get()
        }
    }

    private let context = AppContext(
        appName: "Mail", bundleIdentifier: "com.apple.mail", windowTitle: "Friday plans",
        selectedText: nil, currentActivity: "Writing an email about Friday plans.",
        contextSystemPrompt: nil, contextPrompt: nil, screenshotDataURL: nil,
        screenshotMimeType: nil, screenshotError: nil
    )

    private func service(
        cloud: CloudProbe,
        local: TextProbe,
        usesLocal: Bool = true
    ) -> PostProcessingService {
        PostProcessingService(
            apiKey: "secret",
            // Apple mode must not even need to parse a legacy cloud URL.
            baseURL: "legacy malformed URL",
            preferredModel: "my-custom-cloud-model",
            preferredFallbackModel: "my-fallback-cloud-model",
            transport: { _ in
                await cloud.called()
                throw TestError.cloudCalled
            },
            localTextProcessor: { instructions, prompt in
                try await local.call(instructions: instructions, prompt: prompt)
            },
            usesLocalTextProcessor: usesLocal
        )
    }

    @Test("Apple cleanup uses the local model and never the cloud")
    func appleCleanup() async throws {
        let cloud = CloudProbe()
        let local = TextProbe()
        let result = try await service(cloud: cloud, local: local).postProcess(
            transcript: "let's meet Thursday no actually Wednesday",
            context: context,
            customVocabulary: "Mochi, FreeFlow"
        )
        #expect(result.transcript == "Clean text.")
        #expect(result.prompt.contains(FreeFlowLocalProcessing.appleModelName))
        #expect(!result.prompt.contains("my-custom-cloud-model"))
        #expect(await cloud.calls == 0)
        #expect(await local.requests.count == 1)
        let request = try #require(await local.requests.first)
        #expect(request.instructions.contains("literal dictation cleanup layer"))
        #expect(request.prompt.contains("RAW_TRANSCRIPTION"))
        #expect(request.instructions.contains("Mochi, FreeFlow"))
    }

    @Test("Apple Edit Mode and translation stay local too")
    func appleOtherTransforms() async throws {
        let cloud = CloudProbe()
        let local = TextProbe()
        let service = service(cloud: cloud, local: local)
        _ = try await service.commandTransform(
            selectedText: "old text", voiceCommand: "make it clearer",
            context: context, customVocabulary: ""
        )
        _ = try await service.translateVerbatim(transcript: "Hello", targetLanguage: "Spanish")
        #expect(await cloud.calls == 0)
        #expect(await local.requests.count == 2)
        let requests = await local.requests
        #expect(requests[0].instructions.contains("transform highlighted text"))
        #expect(requests[0].prompt.contains("SELECTED_TEXT"))
        #expect(requests[1].instructions.contains("literal translator"))
        #expect(requests[1].prompt.contains("TRANSCRIPT"))
    }

    @Test("An Apple failure never falls back to either cloud model")
    func appleFailureDoesNotFallBack() async throws {
        let cloud = CloudProbe()
        let local = TextProbe()
        await local.setResult(.failure(TestError.localFailed))
        do {
            _ = try await service(cloud: cloud, local: local).postProcess(
                transcript: "Keep this raw", context: context, customVocabulary: ""
            )
            Issue.record("The local failure should have been thrown")
        } catch TestError.localFailed {
            // Expected: AppState catches this and uses the raw transcript.
        }
        #expect(await cloud.calls == 0)
        #expect(await local.requests.count == 1)
    }

    @Test("Cloud mode keeps its existing request path")
    func cloudModeStillUsesTransport() async throws {
        let cloud = CloudProbe()
        let local = TextProbe()
        let service = PostProcessingService(
            apiKey: "secret", baseURL: "https://example.com/v1",
            preferredModel: "cloud-model",
            transport: { request in
                await cloud.called()
                #expect(request.url?.absoluteString == "https://example.com/v1/chat/completions")
                let data = Data(#"{"choices":[{"message":{"content":"Cloud cleaned."}}]}"#.utf8)
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (data, response)
            },
            localTextProcessor: { _, _ in throw TestError.localFailed },
            usesLocalTextProcessor: false
        )
        let result = try await service.postProcess(
            transcript: "raw", context: context, customVocabulary: ""
        )
        #expect(result.transcript == "Cloud cleaned.")
        #expect(await cloud.calls == 1)
        #expect(await local.requests.isEmpty)
    }

    @Test("Provider URLs are normalized and malformed values throw")
    func providerURLs() throws {
        #expect(try FreeFlowProviderURL.chatCompletions(from: "https://api.groq.com/openai/v1///").absoluteString
            == "https://api.groq.com/openai/v1/chat/completions")
        for value in ["", "not a URL", "ftp://example.com/v1", "https:///v1", "https://example.com/v1?key=secret"] {
            #expect(throws: URLError.self) {
                _ = try FreeFlowProviderURL.chatCompletions(from: value)
            }
        }
    }
}
