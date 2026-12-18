import Foundation
import Testing

@testable import TranslationMCPCore

@Suite("Names and what the repository grants")
struct NamesTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func property(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The entitlements hold the sandbox and the log folder, and no file or network access")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
        #expect(try property("Resources/Info.plist").keys.filter { $0.hasSuffix("UsageDescription") }.isEmpty)
    }

    @Test("A language is named in English beside its identifier")
    func languageNames() async {
        #expect(Format.languageName("es") == "Spanish")
        #expect(Format.languageName("zh-Hant") == "Chinese, Traditional")
        let status = await call(ToolCatalog.getStatusName, ["source": "es", "target": "en"])
        #expect(status.text.contains("\"sourceName\":\"Spanish\""))
        #expect(status.text.contains("\"targetName\":\"English\""))
        let listed = await call(ToolCatalog.listLanguagesName)
        #expect(listed.text.contains("\"name\":\"Spanish\""))
        #expect(listed.objects.map(\.name).contains("French"))
    }

    @Test("The object of a call is the language pair, never a text")
    func pairObjects() async {
        let status = await call(ToolCatalog.getStatusName, ["source": "es", "target": "en"])
        #expect(status.objects == [TouchedObject(name: "Spanish → English", identifier: "es → en")])
        let open = await call(ToolCatalog.getStatusName, ["source": "fr"])
        #expect(open.objects == [TouchedObject(name: "French → the system's preferred language", identifier: "fr → ?")])
        let text = await call(ToolCatalog.getStatusForTextName, ["text": "Una frase inventada para detectar.", "target": "en"])
        #expect(text.objects.first?.name == "a text of 34 characters → English")
        let translated = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "batch": [["clientIdentifier": "a", "sourceText": "secreto inventado"]]])
        #expect(translated.objects == [TouchedObject(name: "Spanish → English", identifier: "es → en")])
        #expect(translated.count == 1)
        #expect(translated.text.contains("\"sourceLanguageName\":\"Spanish\""))
        let everything = (status.objects + text.objects + translated.objects).map { "\($0.name) \($0.identifier ?? "")" }.joined()
        #expect(!everything.contains("secreto"))
    }

    @Test("A failure names the pair and the kind of error, never its text")
    func failures() async {
        let failed = await call(ToolCatalog.translateName, ["installedSource": "en-GB", "target": "en", "batch": [["clientIdentifier": "a", "sourceText": "hello there"]]])
        #expect(failed.isError)
        #expect(failed.failure == "ToolError.translation")
        #expect(failed.objects.map(\.name) == ["English (United Kingdom) → English"])
    }
}
