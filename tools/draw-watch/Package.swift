// swift-tools-version: 6.0
import PackageDescription

// Draws the watch's screens on the Mac, since this Mac has no watch simulator. The views are links to the real files.
let package = Package(
    name: "DrawWatch", platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Chalk", path: "../..")],
    targets: [.executableTarget(name: "DrawWatch", dependencies: [.product(name: "ChalkCore", package: "Chalk")])],
    swiftLanguageModes: [.v5]
)
