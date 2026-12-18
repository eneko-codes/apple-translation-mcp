import Foundation

public final class Arguments {
    private let values: [String: Value]
    private let location: String

    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?, location: String = "") {
        self.values = values ?? [:]
        self.location = location
    }

    private func qualified(_ name: String) -> String { location + name }

    public func allowOnly(_ allowed: [String]) throws {
        guard let unknown = values.keys.sorted().first(where: { !allowed.contains($0) }) else {
            return
        }
        throw ToolError.badArgument(
            name: ToolStandard.echo(qualified(unknown)),
            reason: "no such argument here. Allowed: " + allowed.sorted().joined(separator: ", "))
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    private func wholeNumber(_ name: String) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "a whole number was expected")
        }
        return number
    }

    public func requiredText(_ name: String, longest: Int) throws -> String {
        guard let text = try optionalText(name, longest: longest) else {
            throw ToolError.missingArgument(qualified(name))
        }
        return text
    }

    public func optionalText(_ name: String, longest: Int) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "text was expected")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.badArgument(name: qualified(name), reason: "it is empty")
        }
        guard text.count <= longest else {
            throw ToolError.badArgument(
                name: qualified(name), reason: "it has \(text.count) characters; at most \(longest) are allowed")
        }
        return text
    }

    public func runText(_ name: String, longest: Int) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(qualified(name)) }
        guard let text = raw.stringValue, !text.isEmpty, text.count <= longest else {
            throw ToolError.badArgument(
                name: qualified(name), reason: "text of 1 to \(longest) characters was expected")
        }
        return text
    }

    public func identifier(_ name: String) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(qualified(name)) }
        guard let text = raw.stringValue, !text.isEmpty,
            text.count <= Configuration.maximumClientIdentifierCharacters
        else {
            throw ToolError.badArgument(
                name: qualified(name),
                reason: "text of 1 to \(Configuration.maximumClientIdentifierCharacters) characters was expected")
        }
        return text
    }

    public func language(_ name: String, required: Bool) throws -> String? {
        guard let raw = given(name) else {
            if required { throw ToolError.missingArgument(qualified(name)) }
            return nil
        }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "a language identifier was expected")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Configuration.maximumLanguageIdentifierCharacters,
            !trimmed.contains(where: \.isWhitespace),
            Locale.Language(identifier: trimmed).languageCode != nil
        else {
            throw ToolError.badArgument(
                name: qualified(name),
                reason: "a BCP 47 language identifier such as es, en-GB or zh-Hant was expected, not '\(ToolStandard.echo(text))'")
        }
        return trimmed
    }

    public func strategy(_ name: String = "preferredStrategy") throws -> StrategyName? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue, let strategy = StrategyName(rawValue: text) else {
            throw ToolError.badArgument(
                name: qualified(name),
                reason: "one of " + StrategyName.allCases.map(\.rawValue).joined(separator: ", ") + " was expected")
        }
        return strategy
    }

    public func objects(_ name: String) throws -> [[String: Value]]? {
        guard let raw = given(name) else { return nil }
        guard let entries = raw.arrayValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "an array of objects was expected")
        }
        return try entries.enumerated().map { index, entry in
            guard let object = entry.objectValue else {
                throw ToolError.badArgument(
                    name: qualified("\(name)[\(index)]"), reason: "an object was expected")
            }
            return object
        }
    }

    public func nested(_ object: [String: Value], at path: String) -> Arguments {
        Arguments(object, location: qualified(path) + ".")
    }

    public func flag(_ name: String) throws -> Bool? {
        guard let raw = given(name) else { return nil }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "true or false was expected")
        }
        return flag
    }

    public func finiteNumber(_ name: String, in range: ClosedRange<Double>) throws -> Double {
        guard let raw = given(name) else { throw ToolError.missingArgument(qualified(name)) }
        guard let number = raw.doubleValue, number.isFinite, range.contains(number) else {
            throw ToolError.badArgument(
                name: qualified(name),
                reason: "a number from \(range.lowerBound) to \(range.upperBound) was expected")
        }
        return number
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try wholeNumber(name) else { return fallback }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: Configuration.offsetRange)
        )
    }

    public func requireObject(_ name: String) throws -> [String: Value]? {
        guard let raw = given(name) else { return nil }
        guard let object = raw.objectValue else {
            throw ToolError.badArgument(name: qualified(name), reason: "an object was expected")
        }
        return object
    }
}
