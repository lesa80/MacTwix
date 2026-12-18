// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacTwix",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "Playback"),
        .target(name: "Trackpad"),
        .target(name: "UtilityCore"),
        .executableTarget(name: "MacTwix", dependencies: ["Playback", "Trackpad", "UtilityCore"]),
        .testTarget(name: "UtilityCoreTests", dependencies: ["UtilityCore"]),
        .testTarget(name: "TrackpadTests", dependencies: ["Trackpad"]),
        .testTarget(name: "PlaybackTests", dependencies: ["Playback"])
    ]
)
