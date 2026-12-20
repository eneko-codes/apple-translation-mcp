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

    private static let strategyHelp = "Translation model to prefer."

    private static let strategy = choice(strategyHelp, StrategyName.allCases.map(\.rawValue))

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)


    static let listLanguages = Tool(
        name: listLanguagesName,
        title: "List translation languages",
        description: "Lists the languages Translation supports for a strategy.",
        inputSchema: object(properties: [
            "preferredStrategy": strategy,
            "limit": integer(
                "Languages to list.", range: Configuration.languageLimitRange,
                default: Configuration.defaultLanguageLimit),
            "offset": integer(
                "Languages to skip.", range: Configuration.offsetRange, default: 0),
        ]),
        annotations: readOnly, effect: .read, on: "language"
    )

    static let getStatus = Tool(
        name: getStatusName,
        title: "Get the status of a language pairing",
        description: "Reports whether a pair of languages is installed, downloadable or unsupported for translation.",
        inputSchema: object(
            properties: [
                "source": string("BCP 47 identifier of the source language."),
                "target": string(
                    "BCP 47 identifier of the target language; omitted, the system chooses one."),
                "preferredStrategy": strategy,
            ],
            required: ["source"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )

    static let getStatusForText = Tool(
        name: getStatusForTextName,
        title: "Get the status of a pairing for a sample text",
        description: "Reports whether the language of a sample text can be translated into a target language.",
        inputSchema: object(
            properties: [
                "text": string(
                    "Sample text in one language.", maxLength: Configuration.maximumStatusTextCharacters),
                "target": string(
                    "BCP 47 identifier of the target language; omitted, the system chooses one."),
                "preferredStrategy": strategy,
            ],
            required: ["text"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )

    private static let runSchema = object(
        properties: [
            "text": string("Text of this run.", maxLength: Configuration.maximumCharactersPerItem, minLength: 1),
            "skipsTranslation": .object([
                "type": .string("boolean"),
                "description": .string("Keeps this run untranslated."),
            ]),
            "link": string("Absolute URL attached to this run.", maxLength: Configuration.maximumLinkCharacters),
            "audioTimeRange": object(
                description: "Where this run sits in the audio it came from.",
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
                "Your name for this item, unique in the batch.",
                maxLength: Configuration.maximumClientIdentifierCharacters, minLength: 1),
            "sourceText": string(
                "Plain text to translate, instead of attributedSourceText.",
                maxLength: Configuration.maximumCharactersPerItem),
            "attributedSourceText": .object([
                "type": .string("array"),
                "description": .string(
                    "Text as runs with attributes, instead of sourceText."),
                "items": runSchema,
                "minItems": .int(1),
                "maxItems": .int(Configuration.maximumRunsPerCall),
            ]),
        ], required: ["clientIdentifier"])

    static let translate = Tool(
        name: translateName,
        title: "Translate text",
        description: "Translates a batch of texts from one installed language into another on this Mac.",
        inputSchema: object(
            properties: [
                "installedSource": string("BCP 47 identifier of the language of every text in the batch."),
                "target": string(
                    "BCP 47 identifier of the language to translate into; omitted, the system chooses one."),
                "preferredStrategy": strategy,
                "batch": .object([
                    "type": .string("array"),
                    "description": .string(
                        "Texts to translate."),
                    "items": itemSchema,
                    "minItems": .int(1),
                    "maxItems": .int(Configuration.maximumItems),
                ]),
            ],
            required: ["installedSource", "batch"]),
        annotations: readOnly, effect: .read, on: "language pair"
    )
}
