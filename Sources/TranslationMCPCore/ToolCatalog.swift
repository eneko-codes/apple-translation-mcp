import Foundation

public enum ToolCatalog {

    public static let listLanguagesName = "translation_list_languages"
    public static let getStatusName = "translation_get_language_status"
    public static let getStatusForTextName = "translation_get_language_status_for_text"
    public static let translateName = "translation_translate"

    public static func all() -> [Tool] {
        [listLanguages, getStatus, getStatusForText, translate]
    }

    private static func object(
        description: String? = nil, properties: [String: Value], required: [String] = []
    ) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
            "additionalProperties": .bool(false),
        ]
        if let description { schema["description"] = .string(description) }
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        return .object(schema)
    }

    private static func string(_ description: String, maxLength: Int? = nil, minLength: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": .string("string"), "description": .string(description)]
        if let maxLength { schema["maxLength"] = .int(maxLength) }
        if let minLength { schema["minLength"] = .int(minLength) }
        return .object(schema)
    }

    private static func choice(_ description: String, _ allowed: [String]) -> Value {
        .object([
            "type": .string("string"), "description": .string(description),
            "enum": .array(allowed.map { .string($0) }),
        ])
    }

    private static func integer(
        _ description: String, range: ClosedRange<Int>, default def: Int? = nil
    ) -> Value {
        var schema: [String: Value] = [
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
        ]
        if let def { schema["default"] = .int(def) }
        return .object(schema)
    }

    private static func number(_ description: String, range: ClosedRange<Double>) -> Value {
        .object([
            "type": .string("number"), "description": .string(description),
            "minimum": .double(range.lowerBound), "maximum": .double(range.upperBound),
        ])
    }

    private static let strategyHelp = """
        Translation's model: highFidelity uses the Apple Intelligence models when the Mac \
        has them and otherwise falls back to lowLatency without saying so; lowLatency uses \
        the traditional models, which need the language downloaded. Omit it for the \
        framework's own default, which the result reports.
        """

    private static let strategy = choice(strategyHelp, StrategyName.allCases.map(\.rawValue))

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let languageHelp = """
        BCP 47 language identifier as Foundation's Locale.Language reads it: es, en-GB, \
        zh-Hant, pt-BR.
        """

    static let listLanguages = Tool(
        name: listLanguagesName,
        title: "List translation languages",
        description: """
            Lists the languages that LanguageAvailability.supportedLanguages reports for a \
            strategy. A language that is listed may still need downloading before it \
            translates.

            Returns the strategy used and one row per language, ordered by \
            maximalIdentifier, \(Configuration.defaultLanguageLimit) rows to a page: \
            name (the English name of the minimalIdentifier), minimalIdentifier, maximalIdentifier, languageCode, script, region.
            """,
        inputSchema: object(properties: [
            "preferredStrategy": strategy,
            "limit": integer(
                "Languages in one page.", range: Configuration.languageLimitRange,
                default: Configuration.defaultLanguageLimit),
            "offset": integer(
                "Languages to skip.", range: Configuration.offsetRange, default: 0),
        ]),
        annotations: readOnly, effect: .read, on: "language"
    )

    static let getStatus = Tool(
        name: getStatusName,
        title: "Get the status of a language pairing",
        description: """
            Asks LanguageAvailability.status(from:to:) whether a pairing of two languages is \
            installed, supported (downloadable) or unsupported. Translating from a language \
            to itself, a regional variant included, is unsupported.

            Returns the source and target as given (each with its English name in \
            sourceName and targetName; target and targetName are null when none \
            was given and the system chooses from the person's preferred languages), the \
            strategy, and the status: installed, supported (downloadable) or unsupported.
            """,
        inputSchema: object(
            properties: [
                "source": string("Source language. \(languageHelp)"),
                "target": string(
                    "Target language. Omit to let the system choose from the person's preferred languages. \(languageHelp)"),
                "preferredStrategy": strategy,
            ],
            required: ["source"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )

    static let getStatusForText = Tool(
        name: getStatusForTextName,
        title: "Get the status of a pairing for a sample text",
        description: """
            Asks LanguageAvailability.status(for:to:) to identify the language of a sample \
            text on this Mac and report whether translating it is installed, supported or \
            unsupported. The text is not kept, and the detected language is not reported: the \
            status is for the pairing of that language with the target.

            Returns the target as given (with its English name in targetName; both \
            null when none was given), the strategy, and the status: installed, supported \
            (downloadable) or unsupported. Fails when the language cannot be identified.
            """,
        inputSchema: object(
            properties: [
                "text": string(
                    """
                    Sample text in one language, at least \(Configuration.advisedDetectionCharacters) characters \
                    for reliable detection, at most \(Configuration.maximumStatusTextCharacters).
                    """, maxLength: Configuration.maximumStatusTextCharacters),
                "target": string(
                    "Target language. Omit to let the system choose from the person's preferred languages. \(languageHelp)"),
                "preferredStrategy": strategy,
            ],
            required: ["text"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )

    private static let runSchema = object(
        properties: [
            "text": string("Text of this run, not empty.", maxLength: Configuration.maximumCharactersPerItem, minLength: 1),
            "skipsTranslation": .object([
                "type": .string("boolean"),
                "description": .string("true keeps this run as it is (a name, a code) while the rest is translated."),
            ]),
            "link": string("Absolute URL attached to this run.", maxLength: Configuration.maximumLinkCharacters),
            "audioTimeRange": object(
                description: "Where this run sits in the audio it came from, as Speech reports it; it is kept through the translation when the strategy keeps attributes.",
                properties: [
                    "start": number(
                        "Seconds from the start of the audio.",
                        range: 0...Configuration.maximumTimeRangeSeconds),
                    "duration": number(
                        "Length in seconds.", range: 0...Configuration.maximumTimeRangeSeconds),
                ], required: ["start", "duration"]),
        ], required: ["text"])

    private static let itemSchema = object(
        properties: [
            "clientIdentifier": string(
                "Your name for this item, not empty and unique in the batch; results carry it back.",
                maxLength: Configuration.maximumClientIdentifierCharacters, minLength: 1),
            "sourceText": string(
                "Plain text to translate, not blank. Give this or attributedSourceText.",
                maxLength: Configuration.maximumCharactersPerItem),
            "attributedSourceText": .object([
                "type": .string("array"),
                "description": .string(
                    "Text as runs, in order, each with optional skipsTranslation, link and audioTimeRange. The characters of text and link together count toward the \(Configuration.maximumCharactersPerItem) an item and \(Configuration.maximumCharactersPerCall) a call allow. Give this or sourceText."),
                "items": runSchema,
                "minItems": .int(1),
                "maxItems": .int(Configuration.maximumRunsPerCall),
            ]),
        ], required: ["clientIdentifier"])

    static let translate = Tool(
        name: translateName,
        title: "Translate text",
        description: """
            Translates a batch of texts on this Mac with a TranslationSession made by \
            init(installedSource:target:preferredStrategy:), so both languages must \
            already be installed: this server cannot download one. Every item must be in \
            the installedSource language. Nothing is stored or sent; Apple may collect the \
            bundle identifier and the language pair, never the text. The call is bounded \
            to \(Configuration.translationBudget.components.seconds) seconds.

            Returns the strategy the session prefers and, in request order, one entry per \
            finished item: clientIdentifier, sourceLanguage and sourceLanguageName, targetLanguage \
            and targetLanguageName (identifiers and their English names), targetText, \
            and for an attributed item attributedTargetText, runs with text and the \
            attributes the framework kept. A batch is limited to \
            \(Configuration.maximumItems) items, \(Configuration.maximumCharactersPerItem) \
            characters an item and \(Configuration.maximumCharactersPerCall) characters and \
            \(Configuration.maximumRunsPerCall) runs in all.
            """,
        inputSchema: object(
            properties: [
                "installedSource": string("Language of every text in the batch. \(languageHelp)"),
                "target": string(
                    "Language to translate into. Omit to let the system choose from the person's preferred languages. \(languageHelp)"),
                "preferredStrategy": strategy,
                "batch": .object([
                    "type": .string("array"),
                    "description": .string(
                        "Items to translate, 1 to \(Configuration.maximumItems). Each has a clientIdentifier and either sourceText or attributedSourceText."),
                    "items": itemSchema,
                    "minItems": .int(1),
                    "maxItems": .int(Configuration.maximumItems),
                ]),
            ],
            required: ["installedSource", "batch"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )
}
