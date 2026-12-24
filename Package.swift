// swift-tools-version: 6.2
import PackageDescription

// Platform-independent targets build and test on Linux, where most build agents run.
// Anything that imports AppKit, ScreenCaptureKit or AVFoundation goes in a macOS-only target.
var targets: [Target] = [
    .target(name: "OpenDiveCore"),
    .testTarget(name: "OpenDiveCoreTests", dependencies: ["OpenDiveCore"]),
]
var products: [Product] = [
    .library(name: "OpenDiveCore", targets: ["OpenDiveCore"]),
]

let package = Package(
    name: "OpenDive",
    platforms: [.macOS(.v15)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v6]
)
