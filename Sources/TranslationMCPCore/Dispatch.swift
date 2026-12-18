import Foundation

public struct TranslationTools: ToolHandler {
    private let store: any TranslationStore
    private let timeout: Duration
    private let translationBudget: Duration

    struct Reply {
        let text: String
        let objects: [TouchedObject]

        var count: Int?

        init(_ text: String, objects: [TouchedObject], count: Int? = nil) {
            self.text = text
            self.objects = objects
            self.count = count
        }
    }

    public init(
        store: any TranslationStore, timeout: Duration = Configuration.timeout,
        translationBudget: Duration = Configuration.translationBudget
    ) {
        self.store = store
        self.timeout = timeout
        self.translationBudget = translationBudget
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let declared = Self.declaredObjects(in: parameters)
        let outcome = await Deadline.run(within: timeout) {
            do {
                return Result<Reply, any Error>.success(try await run(parameters))
            } catch {
                return .failure(error)
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(text: reply.text, objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: parameters.name, since: started, objects: declared)
        case nil:
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds)),
                tool: parameters.name, since: started, objects: declared)
        }
    }

    static func declaredObjects(in call: ToolCall) -> [TouchedObject] {
        let arguments = call.arguments ?? [:]
        func language(_ name: String) -> String? {
            arguments[name]?.stringValue.map { String($0.prefix(Configuration.maximumLanguageIdentifierCharacters)) }
        }
        switch call.name {
        case ToolCatalog.getStatusName:
            return [Format.pair(source: language("source"), target: language("target"))]
        case ToolCatalog.getStatusForTextName:
            let characters = arguments["text"]?.stringValue?.count ?? 0
            return [textPair(characters: characters, target: language("target"))]
        case ToolCatalog.translateName:
            return [Format.pair(source: language("installedSource"), target: language("target"))]
        default:
            return []
        }
    }

    static func textPair(characters: Int, target: String?) -> TouchedObject {
        let pair = Format.pair(source: nil, target: target)
        return TouchedObject(
            name: "a text of \(characters) characters → \(target.map(Format.languageName) ?? Format.systemChoice)",
            identifier: pair.identifier)
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant,
        objects: [TouchedObject]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        let bridged = error as NSError
        let reported =
            error as? ToolError
            ?? ToolError.translation(.other(domain: bridged.domain, code: bridged.code))
        return ToolOutput(failure: Diagnostics.kind(of: reported), text: reported.message, objects: objects)
    }

    private func run(_ parameters: ToolCall) async throws -> Reply {
        let arguments = Arguments(parameters.arguments)
        switch parameters.name {
        case ToolCatalog.listLanguagesName: return try await listLanguages(arguments)
        case ToolCatalog.getStatusName: return try await getStatus(arguments)
        case ToolCatalog.getStatusForTextName: return try await getStatusForText(arguments)
        case ToolCatalog.translateName: return try await translate(arguments)
        default: throw ToolError.unknownTool(parameters.name)
        }
    }

    private func listLanguages(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["preferredStrategy", "limit", "offset"])
        let strategy = try arguments.strategy()
        let page = try arguments.page(
            defaultLimit: Configuration.defaultLanguageLimit, limits: Configuration.languageLimitRange)
        let answer = await store.supportedLanguages(strategy: strategy)
        let rows = answer.languages.sorted { $0.maximalIdentifier < $1.maximalIdentifier }
        let text = ToolStandard.page(
            of: rows, limit: page.limit, offset: page.offset, things: "languages",
            notices: arguments.notices
        ) { shown in
            Format.json([
                "preferredStrategy": .string(answer.strategy.rawValue),
                "languages": .array(shown.map(Format.value)),
            ])
        }
        return Reply(
            text,
            objects: rows.dropFirst(page.offset).prefix(page.limit).map {
                TouchedObject(name: Format.languageName($0.minimalIdentifier), identifier: $0.minimalIdentifier)
            })
    }

    private func getStatus(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["source", "target", "preferredStrategy"])
        let source = try arguments.language("source", required: true) ?? ""
        let target = try arguments.language("target", required: false)
        let strategy = try arguments.strategy()
        let answer = await store.status(source: source, target: target, strategy: strategy)
        return Reply(
            Format.json([
                "source": .string(source),
                "sourceName": .string(Format.languageName(source)),
                "target": Format.optional(target),
                "targetName": Format.optional(target.map(Format.languageName)),
                "preferredStrategy": .string(answer.strategy.rawValue),
                "status": .string(answer.status.rawValue),
            ]), objects: [Format.pair(source: source, target: target)])
    }

    private func getStatusForText(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["text", "target", "preferredStrategy"])
        let text = try arguments.requiredText("text", longest: Configuration.maximumStatusTextCharacters)
        let target = try arguments.language("target", required: false)
        let strategy = try arguments.strategy()
        let answer = try await store.status(forText: text, target: target, strategy: strategy)
        return Reply(
            Format.json([
                "target": Format.optional(target),
                "targetName": Format.optional(target.map(Format.languageName)),
                "preferredStrategy": .string(answer.strategy.rawValue),
                "status": .string(answer.status.rawValue),
            ]), objects: [Self.textPair(characters: text.count, target: target)])
    }

    private func translate(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["installedSource", "target", "preferredStrategy", "batch"])
        let request = try Self.parse(arguments)
        let collector = TranslationCollector()
        let outcome = await Deadline.run(within: translationBudget) {
            do {
                try await store.translate(request, into: collector)
                return Result<Void, any Error>.success(())
            } catch {
                return .failure(error)
            }
        }
        let order = request.items.map(\.clientIdentifier)
        let finished = collector.items.sorted {
            (order.firstIndex(of: $0.clientIdentifier) ?? 0) < (order.firstIndex(of: $1.clientIdentifier) ?? 0)
        }
        let strategy = collector.strategy ?? request.strategy

        var stop: String?
        switch outcome {
        case .success?:
            break
        case .failure(let error)?:
            if finished.isEmpty { throw error }
            let message = (error as? ToolError)?.message ?? Self.message(of: error)
            stop = "Stopped after \(finished.count) of \(order.count) translations: \(message)"
        case nil:
            if finished.isEmpty { throw ToolError.timedOut(seconds: Int(translationBudget.components.seconds)) }
            stop = Notice.partial(after: finished.count, things: "translations", narrowBy: "batch")
        }

        let text = ToolStandard.fitting(finished.count) { size in
            let shown = Array(finished.prefix(size))
            let shownIdentifiers = Set(shown.map(\.clientIdentifier))
            let missing = order.filter { !shownIdentifiers.contains($0) }
            var notices = arguments.notices
            if let stop { notices.append(stop) }
            if !missing.isEmpty {
                let reason = shown.count < finished.count
                    ? "left out to keep the result short; send them again in a smaller batch"
                    : "not translated"
                notices.append(
                    "clientIdentifiers \(reason): " + missing.map { "'\(ToolStandard.echo($0))'" }.joined(separator: ", ") + ".")
            }
            return ToolStandard.withNotices(
                notices,
                Format.json([
                    "preferredStrategy": Format.optional(strategy?.rawValue),
                    "translations": .array(shown.map(Format.value)),
                ]))
        }
        return Reply(
            text, objects: [Format.pair(source: request.installedSource, target: request.target)],
            count: finished.count)
    }

    private static func message(of error: any Error) -> String {
        let bridged = error as NSError
        return ToolError.translation(.other(domain: bridged.domain, code: bridged.code)).message
    }

    static func parse(_ arguments: Arguments) throws -> TranslationRequest {
        let source = try arguments.language("installedSource", required: true) ?? ""
        let target = try arguments.language("target", required: false)
        let strategy = try arguments.strategy()
        guard let entries = try arguments.objects("batch") else {
            throw ToolError.missingArgument("batch")
        }
        guard (1...Configuration.maximumItems).contains(entries.count) else {
            throw ToolError.badArgument(
                name: "batch",
                reason: "it has \(entries.count) items; 1 to \(Configuration.maximumItems) are allowed")
        }
        var items: [TranslationItem] = []
        for (index, entry) in entries.enumerated() {
            let item = arguments.nested(entry, at: "batch[\(index)]")
            try item.allowOnly(["clientIdentifier", "sourceText", "attributedSourceText"])
            let identifier = try item.identifier("clientIdentifier")
            guard !items.contains(where: { $0.clientIdentifier == identifier }) else {
                throw ToolError.badArgument(
                    name: "batch[\(index)].clientIdentifier",
                    reason: "'\(ToolStandard.echo(identifier))' is used twice; each must be unique")
            }
            let plain = try item.optionalText("sourceText", longest: Configuration.maximumCharactersPerItem)
            let attributed = try item.objects("attributedSourceText")
            switch (plain, attributed) {
            case (let text?, nil):
                items.append(TranslationItem(clientIdentifier: identifier, source: .plain(text)))
            case (nil, let runs?):
                items.append(
                    TranslationItem(
                        clientIdentifier: identifier,
                        source: .attributed(try parseRuns(runs, item: item, index: index))))
            default:
                throw ToolError.badArgument(
                    name: "batch[\(index)]",
                    reason: "give exactly one of sourceText and attributedSourceText")
            }
        }
        let characters = items.reduce(0) { $0 + $1.source.characterCount }
        guard characters <= Configuration.maximumCharactersPerCall else {
            throw ToolError.badArgument(
                name: "batch",
                reason: "it holds \(characters) characters; at most \(Configuration.maximumCharactersPerCall) are allowed in one call")
        }
        let runs = items.reduce(0) { $0 + $1.source.runCount }
        guard runs <= Configuration.maximumRunsPerCall else {
            throw ToolError.badArgument(
                name: "batch",
                reason: "it holds \(runs) runs; at most \(Configuration.maximumRunsPerCall) are allowed in one call")
        }
        return TranslationRequest(installedSource: source, target: target, strategy: strategy, items: items)
    }

    private static func parseRuns(
        _ runs: [[String: Value]], item: Arguments, index: Int
    ) throws -> [TextRun] {
        guard !runs.isEmpty else {
            throw ToolError.badArgument(name: "batch[\(index)].attributedSourceText", reason: "it has no runs")
        }
        guard runs.count <= Configuration.maximumRunsPerCall else {
            throw ToolError.badArgument(
                name: "batch[\(index)].attributedSourceText",
                reason: "it has \(runs.count) runs; at most \(Configuration.maximumRunsPerCall) are allowed in one call")
        }
        var characters = 0
        let parsed: [TextRun] = try runs.enumerated().map { position, fields in
            let run = item.nested(fields, at: "attributedSourceText[\(position)]")
            try run.allowOnly(["text", "skipsTranslation", "link", "audioTimeRange"])
            let text = try run.runText("text", longest: Configuration.maximumCharactersPerItem)
            characters += text.count
            var link: String?
            if let address = try run.optionalText("link", longest: Configuration.maximumLinkCharacters) {
                guard let url = URL(string: address), url.scheme != nil else {
                    throw ToolError.badArgument(
                        name: "batch[\(index)].attributedSourceText[\(position)].link",
                        reason: "an absolute URL was expected")
                }
                link = address
                characters += address.count
            }
            var range: AudioTimeRange?
            if let fields = try run.requireObject("audioTimeRange") {
                let timing = run.nested(fields, at: "audioTimeRange")
                try timing.allowOnly(["start", "duration"])
                let bounds = 0...Configuration.maximumTimeRangeSeconds
                range = AudioTimeRange(
                    start: try timing.finiteNumber("start", in: bounds),
                    duration: try timing.finiteNumber("duration", in: bounds))
            }
            return TextRun(
                text: text, skipsTranslation: try run.flag("skipsTranslation"), link: link,
                audioTimeRange: range)
        }
        guard characters <= Configuration.maximumCharactersPerItem else {
            throw ToolError.badArgument(
                name: "batch[\(index)].attributedSourceText",
                reason: "it holds \(characters) characters; at most \(Configuration.maximumCharactersPerItem) are allowed in an item")
        }
        return parsed
    }
}
