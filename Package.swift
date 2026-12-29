// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RibbonKeys",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RibbonKeysCore"),
        .executableTarget(name: "RibbonKeys", dependencies: ["RibbonKeysCore"]),
        .testTarget(name: "RibbonKeysCoreTests", dependencies: ["RibbonKeysCore"]),
    ]
)
