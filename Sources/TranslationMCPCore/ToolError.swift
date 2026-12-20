import Foundation

public enum TranslationFailure: Error, Equatable, Sendable {
    case unsupportedSourceLanguage
    case unsupportedTargetLanguage
    case unsupportedLanguagePairing
    case unableToIdentifyLanguage
    case nothingToTranslate
    case alreadyCancelled
    case notInstalled
    case internalError
    case other(domain: String, code: Int)
}

public enum ToolError: Error, Equatable {
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case translation(TranslationFailure)
    case unknownTool(String)
    case timedOut(seconds: Int)

    public var message: String {
        switch self {
        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .translation(let failure):
            return Self.message(for: failure)

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .timedOut(let seconds):
            return """
                The call did not finish within \(seconds) seconds and was abandoned. This \
                server changes nothing, so nothing needs undoing; Translation may keep \
                working on it in the background and its result is discarded. Ask for less: \
                fewer items or shorter texts.
                """
        }
    }

    static func message(for failure: TranslationFailure) -> String {
        switch failure {
        case .unsupportedSourceLanguage:
            return """
                The source language is not supported by Translation. \
                translation_list_languages lists the languages it supports.
                """
        case .unsupportedTargetLanguage:
            return """
                The target language is not supported by Translation. \
                translation_list_languages lists the languages it supports.
                """
        case .unsupportedLanguagePairing:
            return """
                Translation does not support this pairing of source and target. A language \
                is never paired with itself, a regional variant included (English (UK) to \
                English (US) is refused). translation_get_language_status tells whether a pairing \
                is supported.
                """
        case .unableToIdentifyLanguage:
            return """
                Translation could not identify the language of the text. Give at least \
                \(Configuration.advisedDetectionCharacters) characters of running text in \
                one language, or ask translation_get_language_status with the source language.
                """
        case .nothingToTranslate:
            return "Translation found nothing to translate in the text."
        case .alreadyCancelled:
            return "The translation session was already cancelled."
        case .notInstalled:
            return """
                A language of this pairing is not installed, and this server cannot download \
                one: Translation only asks for a download through an app's window. The person \
                installs it in System Settings > General > Language & Region > Translation \
                Languages. translation_get_language_status reports whether a pairing is installed.
                """
        case .internalError:
            return "Translation reported an internal error. Try again."
        case .other(let domain, let code):
            return "Translation failed with error \(ToolStandard.echo(domain)) #\(code)."
        }
    }
}
