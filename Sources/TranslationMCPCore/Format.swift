import Foundation

enum Format {

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }

    static func optional(_ text: String?) -> Value { text.map(Value.string) ?? .null }

    static let namingLocale = Locale(identifier: "en_US")

    static func languageName(_ identifier: String) -> String {
        namingLocale.localizedString(forIdentifier: identifier) ?? identifier
    }

    static let systemChoice = "the system's preferred language"

    static func pair(source: String?, target: String?) -> TouchedObject {
        let from = source.map(languageName) ?? "a text"
        let to = target.map(languageName) ?? systemChoice
        let identifier = "\(source ?? "?") → \(target ?? "?")"
        return TouchedObject(name: "\(from) → \(to)", identifier: identifier)
    }

    static func value(_ language: LanguageRecord) -> Value {
        [
            "name": .string(languageName(language.minimalIdentifier)),
            "minimalIdentifier": .string(language.minimalIdentifier),
            "maximalIdentifier": .string(language.maximalIdentifier),
            "languageCode": optional(language.languageCode),
            "script": optional(language.script),
            "region": optional(language.region),
        ]
    }

    static func value(_ run: TextRun) -> Value {
        var fields: [String: Value] = ["text": .string(run.text)]
        if let skips = run.skipsTranslation { fields["skipsTranslation"] = .bool(skips) }
        if let link = run.link { fields["link"] = .string(link) }
        if let range = run.audioTimeRange {
            fields["audioTimeRange"] = [
                "start": .double(range.start), "duration": .double(range.duration),
            ]
        }
        return .object(fields)
    }

    static func value(_ item: TranslatedItem) -> Value {
        var fields: [String: Value] = [
            "clientIdentifier": .string(item.clientIdentifier),
            "sourceLanguage": .string(item.sourceLanguage),
            "sourceLanguageName": .string(languageName(item.sourceLanguage)),
            "targetLanguage": .string(item.targetLanguage),
            "targetLanguageName": .string(languageName(item.targetLanguage)),
            "targetText": .string(item.targetText),
        ]
        if let runs = item.attributedTargetText {
            fields["attributedTargetText"] = .array(runs.map(value))
        }
        return .object(fields)
    }
}
