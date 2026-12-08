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
        .target(name: "PrismGlass", resources: [.process("Resources")]),
        .executableTarget(name: "PrismDemo", dependencies: ["PrismGlass"]),
        .testTarget(name: "PrismGlassTests", dependencies: ["PrismGlass"], resources: [.copy("Fixtures")])
    ],
    swiftLanguageVersions: [.v5]
)
