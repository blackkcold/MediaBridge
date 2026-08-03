// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MediaBridge",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MediaBridgeCore", targets: ["MediaBridgeCore"]),
        .executable(name: "MediaBridge", targets: ["MediaBridgeApp"])
    ],
    targets: [
        .target(
            name: "MediaBridgeCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("QuickLookThumbnailing")
            ]
        ),
        .executableTarget(
            name: "MediaBridgeApp",
            dependencies: ["MediaBridgeCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "MediaBridgeCoreTests",
            dependencies: ["MediaBridgeCore"]
        )
    ]
)
