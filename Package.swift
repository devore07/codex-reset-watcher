// swift-tools-version: 6.0

import PackageDescription

var products: [Product] = [
    .executable(name: "ClaudeUsageBridge", targets: ["ClaudeUsageBridge"])
]
var targets: [Target] = [
    .target(name: "ClaudeUsageCore"),
    .executableTarget(name: "ClaudeUsageBridge", dependencies: ["ClaudeUsageCore"]),
    .testTarget(name: "ClaudeUsageCoreTests", dependencies: ["ClaudeUsageCore"]),
]
#if os(macOS)
    products.append(.executable(name: "CodexResetWatcher", targets: ["CodexResetWatcher"]))
    targets += [
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"
        ),
        .executableTarget(name: "CodexResetWatcher", dependencies: ["ClaudeUsageCore", "Sparkle"]),
        .testTarget(name: "CodexResetWatcherTests", dependencies: ["CodexResetWatcher", "ClaudeUsageCore"]),
    ]
#endif

let package = Package(
    name: "CodexResetWatcher",
    platforms: [
        .macOS(.v14)
    ],
    products: products,
    targets: targets
)
