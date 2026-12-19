// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AudioCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AudioCore"),
        .testTarget(name: "AudioCoreTests", dependencies: ["AudioCore"])
    ]
)
