// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "StringsGen",
    platforms: [
        .iOS(.v17),
        // The generator runs on the build host, and tests run with `swift test`.
        .macOS(.v14),
    ],
    products: [
        .library(name: "StringsGen", targets: ["StringsGen"]),
        .library(name: "StringsGenCrowdin", targets: ["StringsGenCrowdin"]),
        .plugin(name: "StringsGenPlugin", targets: ["StringsGenPlugin"]),
    ],
    targets: [
        // String Catalog model and format specifiers, shared by the generator and the runtime.
        .target(
            name: "StringsGenCatalog",
            swiftSettings: swiftSettings
        ),
        // Swift code generation; a library so it can be tested apart from the executable.
        .target(
            name: "StringsGenSymbols",
            dependencies: ["StringsGenCatalog"],
            swiftSettings: swiftSettings
        ),
        // Only the plugin runs it, so it is not a product. Its name must differ from `StringsGen` in more than
        // case, or both share one build folder on a case-insensitive disk.
        .executableTarget(
            name: "StringsGenTool",
            dependencies: ["StringsGenSymbols"],
            swiftSettings: swiftSettings
        ),
        .plugin(
            name: "StringsGenPlugin",
            capability: .buildTool(),
            dependencies: ["StringsGenTool"]
        ),
        .target(
            name: "StringsGen",
            dependencies: ["StringsGenCatalog"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "StringsGenCrowdin",
            dependencies: ["StringsGen"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "StringsGenCatalogTests",
            dependencies: ["StringsGenCatalog"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "StringsGenTests",
            dependencies: ["StringsGen", "StringsGenCatalog"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "StringsGenCrowdinTests",
            dependencies: ["StringsGenCrowdin", "StringsGen", "StringsGenCatalog"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "StringsGenSymbolsTests",
            dependencies: ["StringsGenSymbols", "StringsGenCatalog"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
    ]
)
