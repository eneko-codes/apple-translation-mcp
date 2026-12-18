import Foundation

public enum TranslationMCPServer {

    public static let name = "apple-translation-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Translates text on this Mac through Apple's Translation framework, on the device: no network and no file is used, and nothing is changed. Each tool's description holds what it needs.

        The source language is always named, and both languages must already be installed: this server cannot download one, so the person installs it in System Settings > General > Language & Region > Translation Languages. A language is never paired with itself, a regional variant included. A call answers within \(Configuration.timeout.components.seconds) seconds; translation_translate stops at \(Configuration.translationBudget.components.seconds) and names the items not translated.
        """

    public static func run(store: any TranslationStore = SystemTranslationStore()) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: TranslationTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(
        tools: TranslationTools, log: @escaping @Sendable (String) -> Void
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
