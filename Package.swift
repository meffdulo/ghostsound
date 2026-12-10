// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GhostSoundCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    targets: [
        .target(name: "GhostSoundCore", path: "GhostSound/Models"),
        .testTarget(name: "GhostSoundCoreTests", dependencies: ["GhostSoundCore"], path: "GhostSoundTests")
    ]
)
