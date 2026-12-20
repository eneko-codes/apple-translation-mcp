import Foundation

public enum TranslationMCPServer {

    public static let name = "apple-translation-mcp"
    public static let version = "2.0.0"

    public static func run(store: any TranslationStore = SystemTranslationStore()) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: TranslationTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(
        tools: TranslationTools, log: @escaping @Sendable (String) -> Void
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
