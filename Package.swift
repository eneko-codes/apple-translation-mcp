// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-translation-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "TranslationMCPCore"),
        .executableTarget(
            name: "apple-translation-mcp",
            dependencies: ["TranslationMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "TranslationMCPCoreTests", dependencies: ["TranslationMCPCore"]),
    ]
)
