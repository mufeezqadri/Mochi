// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mochi",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Automatic updates (signed appcast, EdDSA-verified downloads).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Mochi",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Mochi",
            linkerSettings: [
                // Sparkle.framework ships inside the app, in Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .executableTarget(
            name: "mochi-hook",
            path: "Sources/MochiHook"
        ),
        .testTarget(
            name: "MochiTests",
            dependencies: ["Mochi"],
            path: "Tests/MochiTests"
        ),
    ]
)
