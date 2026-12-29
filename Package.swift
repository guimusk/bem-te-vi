// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BemTeVi",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "BirdKit"),
        .target(name: "BirdCore"),
        .executableTarget(name: "BemTeVi", dependencies: ["BirdCore", "BirdKit"]),
        // For development only: draws the app icon and frames of the animation.
        .executableTarget(name: "birdtool", dependencies: ["BirdKit"]),
        .testTarget(name: "BirdCoreTests", dependencies: ["BirdCore"]),
        .testTarget(name: "BirdKitTests", dependencies: ["BirdKit"], resources: [.copy("Fixtures")]),
    ]
)
