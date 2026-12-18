import Foundation

public protocol TranslationStore: Sendable {
    func supportedLanguages(strategy: StrategyName?) async -> (
        strategy: StrategyName, languages: [LanguageRecord]
    )

    func status(source: String, target: String?, strategy: StrategyName?) async -> (
        strategy: StrategyName, status: AvailabilityStatus
    )

    func status(forText text: String, target: String?, strategy: StrategyName?) async throws -> (
        strategy: StrategyName, status: AvailabilityStatus
    )

    func translate(_ request: TranslationRequest, into collector: TranslationCollector) async throws
}
