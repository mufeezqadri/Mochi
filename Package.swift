// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mochi",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Automatic updates (signed appcast, EdDSA-verified downloads).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Mochi",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                "FreeFlow",
            ],
            path: "Sources/Mochi",
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ],
            linkerSettings: [
                // Sparkle.framework ships inside the app, in Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .executableTarget(
            name: "mochi-hook",
            path: "Sources/MochiHook"
        ),
        // FreeFlow's dictation engine, vendored (see Vendor/freeflow/README.md).
        // It is written for Swift 5, so it keeps that language mode; Mochi
        // talks to it through the @MainActor `FreeFlowBridge` only.
        .target(
            name: "FreeFlow",
            path: "Vendor/freeflow",
            exclude: ["LICENSE", "README.md", "UPSTREAM_COMMIT"],
            sources: ["Sources", "Mochi"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MochiTests",
            dependencies: ["Mochi"],
            path: "Tests/MochiTests"
        ),
        .testTarget(
            name: "FreeFlowTests",
            dependencies: ["FreeFlow"],
            path: "Tests/FreeFlowTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
