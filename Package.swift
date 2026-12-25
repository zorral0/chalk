// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Chalk",
    platforms: [.macOS(.v15), .iOS(.v18), .watchOS(.v11)],
    products: [.library(name: "ChalkCore", targets: ["ChalkCore"])],
    targets: [
        .target(name: "ChalkCore"),
        .testTarget(name: "ChalkCoreTests", dependencies: ["ChalkCore"]),
    ],
    swiftLanguageModes: [.v5]
)
