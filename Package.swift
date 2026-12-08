// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PrismGlassNative",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [
        .library(name: "PrismGlass", targets: ["PrismGlass"]),
        .executable(name: "PrismDemo", targets: ["PrismDemo"])
    ],
    targets: [
        .target(
            name: "PrismGlass",
            path: "swift/Sources/PrismGlass",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "PrismDemo",
            dependencies: ["PrismGlass"],
            path: "swift/Sources/PrismDemo"
        ),
        .testTarget(
            name: "PrismGlassTests",
            dependencies: ["PrismGlass"],
            path: "swift/Tests/PrismGlassTests",
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageVersions: [.v5]
)
