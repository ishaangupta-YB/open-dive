// swift-tools-version: 6.2
import PackageDescription

// Platform-independent targets build and test on Linux, where most build agents run.
// Anything that imports AppKit, ScreenCaptureKit or AVFoundation goes in a macOS-only target.
var targets: [Target] = [
    .target(name: "OpenDiveCore"),
    // In-memory desktop and scripted model, shared by every test target.
    .target(name: "OpenDiveTestKit", dependencies: ["OpenDiveCore"]),
    .testTarget(name: "OpenDiveCoreTests", dependencies: ["OpenDiveCore", "OpenDiveTestKit"]),
]
var products: [Product] = [
    .library(name: "OpenDiveCore", targets: ["OpenDiveCore"]),
]

#if os(macOS)
targets += [
    .target(name: "OpenDiveMac", dependencies: ["OpenDiveCore"]),
    .executableTarget(name: "OpenDiveApp", dependencies: ["OpenDiveCore", "OpenDiveMac"]),
    .testTarget(name: "OpenDiveMacTests", dependencies: ["OpenDiveMac", "OpenDiveTestKit"]),
]
products.append(.executable(name: "OpenDiveApp", targets: ["OpenDiveApp"]))
#endif

let package = Package(
    name: "OpenDive",
    platforms: [.macOS(.v15)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v6]
)
