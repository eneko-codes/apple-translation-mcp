import Foundation
import Testing

@testable import TranslationMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    @Test("Exactly the four tools, all named translation_")
    func names() {
        #expect(ToolCatalog.all().map(\.name) == [
            "translation_list_languages", "translation_get_language_status",
            "translation_get_language_status_for_text", "translation_translate",
        ])
    }

    @Test("Every description is inside the limit")
    func lengths() {
        #expect(ToolStandard.overlongDescriptions(ToolCatalog.all()).isEmpty)
    }

    @Test("Every schema refuses unlisted arguments and every bound it states is the code's")
    func schemas() throws {
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
        }
        let translate = try #require(ToolCatalog.translate.inputSchema.objectValue?["properties"]?.objectValue?["batch"]?.objectValue)
        #expect(translate["maxItems"] == .int(Configuration.maximumItems))
        let listProperties = try #require(ToolCatalog.listLanguages.inputSchema.objectValue?["properties"]?.objectValue)
        #expect(listProperties["limit"]?.objectValue?["maximum"] == .int(Configuration.languageLimitRange.upperBound))
        #expect(listProperties["limit"]?.objectValue?["default"] == .int(Configuration.defaultLanguageLimit))
        #expect(listProperties["offset"]?.objectValue?["maximum"] == .int(Configuration.offsetRange.upperBound))
        let item = try #require(translate["items"]?.objectValue?["properties"]?.objectValue)
        let runs = try #require(item["attributedSourceText"]?.objectValue)
        #expect(runs["maxItems"] == .int(Configuration.maximumRunsPerCall))
        let run = try #require(runs["items"]?.objectValue?["properties"]?.objectValue)
        #expect(run["link"]?.objectValue?["maxLength"] == .int(Configuration.maximumLinkCharacters))
        #expect(run["text"]?.objectValue?["maxLength"] == .int(Configuration.maximumCharactersPerItem))
    }

    @Test("The three version files agree")
    func version() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try JSONDecoder().decode(Value.self, from: Data(contentsOf: root.appendingPathComponent("extension/manifest.json")))
        let plist = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: root.appendingPathComponent("Resources/Info.plist")), format: nil) as? [String: Any])
        #expect(manifest.objectValue?["version"]?.stringValue == TranslationMCPServer.version)
        #expect(plist["CFBundleShortVersionString"] as? String == TranslationMCPServer.version)
        #expect(plist["CFBundleIdentifier"] as? String == "codes.eneko.apple-translation-mcp")
    }

    @Test("The manifest lists exactly the catalogue's tools")
    func manifestTools() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try JSONDecoder().decode(Value.self, from: Data(contentsOf: root.appendingPathComponent("extension/manifest.json")))
        let names = manifest.objectValue?["tools"]?.arrayValue?.compactMap { $0.objectValue?["name"]?.stringValue }
        #expect(names == ToolCatalog.all().map(\.name))
    }
}
