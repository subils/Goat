// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HerdrKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HerdrKit", targets: ["HerdrKit"])
    ],
    targets: [
        .target(
            name: "HerdrKit",
            linkerSettings: [.linkedFramework("Security")]
        ),
        .testTarget(name: "HerdrKitTests", dependencies: ["HerdrKit"])
    ],
    // Swift 5 semantics: tools 6.0 is not a move to the Swift 6 language mode.
    swiftLanguageModes: [.v5]
)
