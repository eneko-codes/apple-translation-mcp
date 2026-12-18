import CoreMedia
import Foundation
import Speech
import Translation

public struct SystemTranslationStore: TranslationStore {

    public init() {}

    private func availability(_ strategy: StrategyName?) -> LanguageAvailability {
        guard let strategy else { return LanguageAvailability() }
        return LanguageAvailability(preferredStrategy: Self.native(strategy))
    }

    private static func native(_ strategy: StrategyName) -> TranslationSession.Strategy {
        switch strategy {
        case .highFidelity: return .highFidelity
        case .lowLatency: return .lowLatency
        }
    }

    private static func name(_ strategy: TranslationSession.Strategy) -> StrategyName {
        strategy == .highFidelity ? .highFidelity : .lowLatency
    }

    private static func status(_ status: LanguageAvailability.Status) -> AvailabilityStatus {
        switch status {
        case .installed: return .installed
        case .supported: return .supported
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    private static func language(_ identifier: String?) -> Locale.Language? {
        identifier.map { Locale.Language(identifier: $0) }
    }

    public func supportedLanguages(strategy: StrategyName?) async -> (
        strategy: StrategyName, languages: [LanguageRecord]
    ) {
        let availability = availability(strategy)
        let languages = await availability.supportedLanguages.map { language in
            LanguageRecord(
                minimalIdentifier: language.minimalIdentifier,
                maximalIdentifier: language.maximalIdentifier,
                languageCode: language.languageCode?.identifier,
                script: language.script?.identifier,
                region: language.region?.identifier)
        }
        return (Self.name(availability.preferredStrategy), languages)
    }

    public func status(source: String, target: String?, strategy: StrategyName?) async -> (
        strategy: StrategyName, status: AvailabilityStatus
    ) {
        let availability = availability(strategy)
        let status = await availability.status(
            from: Locale.Language(identifier: source), to: Self.language(target))
        return (Self.name(availability.preferredStrategy), Self.status(status))
    }

    public func status(forText text: String, target: String?, strategy: StrategyName?) async throws
        -> (strategy: StrategyName, status: AvailabilityStatus)
    {
        let availability = availability(strategy)
        do {
            let status = try await availability.status(for: text, to: Self.language(target))
            return (Self.name(availability.preferredStrategy), Self.status(status))
        } catch {
            throw Self.failure(error)
        }
    }

    public func translate(
        _ request: TranslationRequest, into collector: TranslationCollector
    ) async throws {
        let source = Locale.Language(identifier: request.installedSource)
        let target = Self.language(request.target)
        let session: TranslationSession
        if let strategy = request.strategy {
            session = TranslationSession(
                installedSource: source, target: target, preferredStrategy: Self.native(strategy))
        } else {
            session = TranslationSession(installedSource: source, target: target)
        }
        collector.record(strategy: Self.name(session.preferredStrategy))

        let plain: [(identifier: String, text: String)] = request.items.compactMap { item in
            if case .plain(let text) = item.source { return (item.clientIdentifier, text) }
            return nil
        }
        let attributed: [(identifier: String, runs: [TextRun])] = request.items.compactMap { item in
            if case .attributed(let runs) = item.source { return (item.clientIdentifier, runs) }
            return nil
        }
        let requested = Set(request.items.map(\.clientIdentifier))

        do {
            if !plain.isEmpty {
                let requests = plain.map {
                    TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.identifier)
                }
                for try await response in session.translate(batch: requests) {
                    guard let identifier = response.clientIdentifier, requested.contains(identifier)
                    else { continue }
                    collector.add(Self.item(response, identifier: identifier))
                }
            }
            for entry in attributed {
                let response = try await session.translate(Self.attributedString(entry.runs))
                collector.add(Self.item(response, identifier: entry.identifier))
            }
        } catch {
            throw Self.failure(error)
        }
    }

    private static func item(
        _ response: TranslationSession.Response, identifier: String
    ) -> TranslatedItem {
        TranslatedItem(
            clientIdentifier: identifier,
            sourceLanguage: response.sourceLanguage.minimalIdentifier,
            targetLanguage: response.targetLanguage.minimalIdentifier,
            targetText: response.targetText,
            attributedTargetText: response.attributedTargetText.map(runs))
    }

    static func attributedString(_ runs: [TextRun]) -> AttributedString {
        var whole = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            if let skips = run.skipsTranslation { piece.translation.skipsTranslation = skips }
            if let link = run.link { piece.link = URL(string: link) }
            if let range = run.audioTimeRange {
                piece[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] = CMTimeRange(
                    start: CMTime(seconds: range.start, preferredTimescale: 1_000_000),
                    duration: CMTime(seconds: range.duration, preferredTimescale: 1_000_000))
            }
            whole.append(piece)
        }
        return whole
    }

    static func runs(_ text: AttributedString) -> [TextRun] {
        text.runs.map { run in
            let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self]
            return TextRun(
                text: String(text[run.range].characters),
                skipsTranslation: run.translation.skipsTranslation,
                link: run.link?.absoluteString,
                audioTimeRange: range.map {
                    AudioTimeRange(start: $0.start.seconds, duration: $0.duration.seconds)
                })
        }
    }

    static func failure(_ error: any Error) -> any Error {
        if error is ToolError || error is CancellationError { return error }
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
        if let match = known.first(where: { $0.0 ~= error }) {
            return ToolError.translation(match.1)
        }
        let bridged = error as NSError
        return ToolError.translation(.other(domain: bridged.domain, code: bridged.code))
    }
}
