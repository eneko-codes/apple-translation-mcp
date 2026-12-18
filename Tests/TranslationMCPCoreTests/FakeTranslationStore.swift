import Foundation

@testable import TranslationMCPCore

struct FakeTranslationStore: TranslationStore {

    enum Behavior: Sendable {
        case translate
        case translateReversed
        case fail(TranslationFailure)
        case finishThenHang(Int)
        case finishThenFail(Int, TranslationFailure)
        case inflate(Int)
    }

    var languages: [LanguageRecord] = FakeTranslationStore.sampleLanguages
    var behavior: Behavior = .translate
    var installed: Set<String> = ["es", "en", "fr"]

    static let sampleLanguages: [LanguageRecord] = [
        LanguageRecord(minimalIdentifier: "es", maximalIdentifier: "es-Latn-ES", languageCode: "es", script: "Latn", region: "ES"),
        LanguageRecord(minimalIdentifier: "en", maximalIdentifier: "en-Latn-US", languageCode: "en", script: "Latn", region: "US"),
        LanguageRecord(minimalIdentifier: "fr", maximalIdentifier: "fr-Latn-FR", languageCode: "fr", script: "Latn", region: "FR"),
    ]

    func supportedLanguages(strategy: StrategyName?) async -> (strategy: StrategyName, languages: [LanguageRecord]) {
        (strategy ?? .highFidelity, languages)
    }

    private func decide(_ source: String, _ target: String?) -> AvailabilityStatus {
        let sourceCode = Locale.Language(identifier: source).minimalIdentifier
        let targetCode = target.map { Locale.Language(identifier: $0).minimalIdentifier }
        if sourceCode == targetCode { return .unsupported }
        guard languages.contains(where: { $0.minimalIdentifier == sourceCode }) else { return .unsupported }
        return installed.contains(sourceCode) ? .installed : .supported
    }

    func status(source: String, target: String?, strategy: StrategyName?) async -> (strategy: StrategyName, status: AvailabilityStatus) {
        (strategy ?? .highFidelity, decide(source, target))
    }

    func status(forText text: String, target: String?, strategy: StrategyName?) async throws -> (strategy: StrategyName, status: AvailabilityStatus) {
        guard text.count >= Configuration.advisedDetectionCharacters else {
            throw ToolError.translation(.unableToIdentifyLanguage)
        }
        return (strategy ?? .highFidelity, .installed)
    }

    func translate(_ request: TranslationRequest, into collector: TranslationCollector) async throws {
        collector.record(strategy: request.strategy ?? .highFidelity)
        let target = Locale.Language(identifier: request.target ?? "en").minimalIdentifier
        let source = Locale.Language(identifier: request.installedSource).minimalIdentifier
        switch decide(request.installedSource, request.target) {
        case .unsupported: throw ToolError.translation(.unsupportedLanguagePairing)
        case .supported: throw ToolError.translation(.notInstalled)
        case .installed: break
        }
        func translated(_ item: TranslationItem) -> TranslatedItem {
            switch item.source {
            case .plain(let text):
                return TranslatedItem(clientIdentifier: item.clientIdentifier, sourceLanguage: source, targetLanguage: target, targetText: "[\(target)] " + text)
            case .attributed(let runs):
                let translatedRuns = runs.map {
                    TextRun(text: $0.skipsTranslation == true ? $0.text : "[\(target)] " + $0.text, skipsTranslation: $0.skipsTranslation, link: $0.link, audioTimeRange: $0.audioTimeRange)
                }
                return TranslatedItem(clientIdentifier: item.clientIdentifier, sourceLanguage: source, targetLanguage: target, targetText: translatedRuns.map(\.text).joined(), attributedTargetText: translatedRuns)
            }
        }
        switch behavior {
        case .translate:
            for item in request.items { collector.add(translated(item)) }
        case .inflate(let factor):
            for item in request.items {
                var done = translated(item)
                done.targetText = String(repeating: done.targetText, count: factor)
                collector.add(done)
            }
        case .translateReversed:
            for item in request.items.reversed() { collector.add(translated(item)) }
        case .fail(let failure):
            throw ToolError.translation(failure)
        case .finishThenHang(let count):
            for item in request.items.prefix(count) { collector.add(translated(item)) }
            try await Task.sleep(for: .seconds(3600))
        case .finishThenFail(let count, let failure):
            for item in request.items.prefix(count) { collector.add(translated(item)) }
            throw ToolError.translation(failure)
        }
    }
}

func call(
    _ tool: String, _ arguments: [String: Value] = [:], store: FakeTranslationStore = FakeTranslationStore(),
    budget: Duration = .seconds(5)
) async -> ToolOutput {
    await TranslationTools(store: store, timeout: .seconds(10), translationBudget: budget)
        .handle(ToolCall(name: tool, arguments: arguments))
}
