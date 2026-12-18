import Foundation
import Testing
import Translation

@testable import TranslationMCPCore

@Suite("System store conversions")
struct SystemTranslationStoreTests {

    @Test("Runs become an attributed string and come back with their link, skip and time range")
    func runsRoundTrip() throws {
        let runs = [
            TextRun(text: "El tren ", audioTimeRange: AudioTimeRange(start: 1.5, duration: 0.5)),
            TextRun(text: "ACME Ltd", skipsTranslation: true, link: "https://example.com/x"),
            TextRun(text: " sale hoy."),
        ]
        let attributed = SystemTranslationStore.attributedString(runs)
        #expect(String(attributed.characters) == "El tren ACME Ltd sale hoy.")
        let back = SystemTranslationStore.runs(attributed)
        #expect(back.map(\.text) == ["El tren ", "ACME Ltd", " sale hoy."])
        #expect(back[0].audioTimeRange == AudioTimeRange(start: 1.5, duration: 0.5))
        #expect(back[1].skipsTranslation == true)
        #expect(back[1].link == "https://example.com/x")
        #expect(back[2].link == nil)
        #expect(back[2].audioTimeRange == nil)
    }

    @Test("Every error Translation names maps to its own failure, and anything else keeps its domain and code")
    func failureMapping() {
        let known: [(TranslationError, TranslationFailure)] = [
            (.unsupportedSourceLanguage, .unsupportedSourceLanguage),
            (.unsupportedTargetLanguage, .unsupportedTargetLanguage),
            (.unsupportedLanguagePairing, .unsupportedLanguagePairing),
            (.unableToIdentifyLanguage, .unableToIdentifyLanguage),
            (.nothingToTranslate, .nothingToTranslate),
            (.alreadyCancelled, .alreadyCancelled),
            (.notInstalled, .notInstalled),
            (.internalError, .internalError),
        ]
        for (native, expected) in known {
            #expect(SystemTranslationStore.failure(native) as? ToolError == .translation(expected), "\(expected)")
        }
        let foreign = NSError(domain: "InventedDomain", code: 42)
        #expect(
            SystemTranslationStore.failure(foreign) as? ToolError
                == .translation(.other(domain: "InventedDomain", code: 42)))
    }

    @Test("A tool error and a cancellation pass through unchanged")
    func passThrough() {
        #expect(SystemTranslationStore.failure(ToolError.unknownTool("x")) as? ToolError == .unknownTool("x"))
        #expect(SystemTranslationStore.failure(CancellationError()) is CancellationError)
    }

    @Test("Each failure has its own wording, and an unknown one names only its domain and code")
    func failureWording() {
        let named: [TranslationFailure] = [
            .unsupportedSourceLanguage, .unsupportedTargetLanguage, .unsupportedLanguagePairing,
            .unableToIdentifyLanguage, .nothingToTranslate, .alreadyCancelled, .notInstalled, .internalError,
        ]
        #expect(Set(named.map { ToolError.translation($0).message }).count == named.count)
        #expect(
            ToolError.translation(.other(domain: "InventedDomain", code: 7)).message
                == "Translation failed with error InventedDomain #7.")
    }
}
