// swift-tools-version: 6.0
import PackageDescription

// Draws the moving figures on the Mac, to look them all over at once.
let package = Package(
    name: "DrawMoves", platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Chalk", path: "../..")],
    targets: [.executableTarget(name: "DrawMoves", dependencies: [.product(name: "ChalkCore", package: "Chalk")])],
    swiftLanguageModes: [.v5]
)
