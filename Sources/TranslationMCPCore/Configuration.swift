import Foundation

public enum Configuration {

    public static let timeout = Duration.seconds(150)
    public static let translationBudget = Duration.seconds(120)

    public static let languageLimitRange = 1...100
    public static let defaultLanguageLimit = 50
    public static let offsetRange = 0...100_000

    public static let maximumItems = 20
    public static let maximumCharactersPerItem = 2_000
    public static let maximumCharactersPerCall = 6_000
    public static let maximumRunsPerCall = 150
    public static let maximumLinkCharacters = 200
    public static let maximumClientIdentifierCharacters = 64
    public static let maximumStatusTextCharacters = 2_000
    public static let advisedDetectionCharacters = 20
    public static let maximumLanguageIdentifierCharacters = 40
    public static let maximumTimeRangeSeconds = 1_000_000_000.0
}
