import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// FreeFlow's type-erased bridge into Apple's on-device Foundation Model.
/// Audio transcription is separate and still uses the provider chosen in
/// FreeFlow Settings; this performs text cleanup and text-only app context.
enum AppleDictationCleaner {
    static func clean(instructions: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let status = AppleModel.status()
            guard status == .ready else { throw BrainError.appleUnavailable(status) }
            let session = LanguageModelSession(instructions: instructions)
            return try await session.respond(
                to: prompt,
                options: GenerationOptions(temperature: 0)
            ).content
        }
        #endif
        throw BrainError.appleUnavailable(.unsupported)
    }
}
