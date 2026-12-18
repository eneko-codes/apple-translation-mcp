import Foundation
import Synchronization

public enum StrategyName: String, Sendable, CaseIterable {
    case highFidelity
    case lowLatency
}

public enum AvailabilityStatus: String, Sendable {
    case installed
    case supported
    case unsupported
}

public struct LanguageRecord: Sendable, Equatable {
    public var minimalIdentifier: String
    public var maximalIdentifier: String
    public var languageCode: String?
    public var script: String?
    public var region: String?

    public init(
        minimalIdentifier: String, maximalIdentifier: String, languageCode: String? = nil,
        script: String? = nil, region: String? = nil
    ) {
        self.minimalIdentifier = minimalIdentifier
        self.maximalIdentifier = maximalIdentifier
        self.languageCode = languageCode
        self.script = script
        self.region = region
    }
}

public struct AudioTimeRange: Sendable, Equatable {
    public var start: Double
    public var duration: Double

    public init(start: Double, duration: Double) {
        self.start = start
        self.duration = duration
    }
}

public struct TextRun: Sendable, Equatable {
    public var text: String
    public var skipsTranslation: Bool?
    public var link: String?
    public var audioTimeRange: AudioTimeRange?

    public init(
        text: String, skipsTranslation: Bool? = nil, link: String? = nil,
        audioTimeRange: AudioTimeRange? = nil
    ) {
        self.text = text
        self.skipsTranslation = skipsTranslation
        self.link = link
        self.audioTimeRange = audioTimeRange
    }
}

public enum SourceText: Sendable, Equatable {
    case plain(String)
    case attributed([TextRun])

    var characterCount: Int {
        switch self {
        case .plain(let text): return text.count
        case .attributed(let runs): return runs.reduce(0) { $0 + $1.text.count + ($1.link?.count ?? 0) }
        }
    }

    var runCount: Int {
        switch self {
        case .plain: return 0
        case .attributed(let runs): return runs.count
        }
    }
}

public struct TranslationItem: Sendable, Equatable {
    public var clientIdentifier: String
    public var source: SourceText

    public init(clientIdentifier: String, source: SourceText) {
        self.clientIdentifier = clientIdentifier
        self.source = source
    }
}

public struct TranslatedItem: Sendable, Equatable {
    public var clientIdentifier: String
    public var sourceLanguage: String
    public var targetLanguage: String
    public var targetText: String
    public var attributedTargetText: [TextRun]?

    public init(
        clientIdentifier: String, sourceLanguage: String, targetLanguage: String,
        targetText: String, attributedTargetText: [TextRun]? = nil
    ) {
        self.clientIdentifier = clientIdentifier
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.targetText = targetText
        self.attributedTargetText = attributedTargetText
    }
}

public struct TranslationRequest: Sendable, Equatable {
    public var installedSource: String
    public var target: String?
    public var strategy: StrategyName?
    public var items: [TranslationItem]

    public init(
        installedSource: String, target: String?, strategy: StrategyName?, items: [TranslationItem]
    ) {
        self.installedSource = installedSource
        self.target = target
        self.strategy = strategy
        self.items = items
    }
}

public final class TranslationCollector: Sendable {
    private struct State {
        var strategy: StrategyName?
        var items: [TranslatedItem] = []
    }

    private let state = Mutex(State())

    public init() {}

    public func record(strategy: StrategyName) {
        state.withLock { $0.strategy = strategy }
    }

    public func add(_ item: TranslatedItem) {
        state.withLock { state in
            if !state.items.contains(where: { $0.clientIdentifier == item.clientIdentifier }) {
                state.items.append(item)
            }
        }
    }

    public var strategy: StrategyName? { state.withLock { $0.strategy } }

    public var items: [TranslatedItem] { state.withLock { $0.items } }
}
