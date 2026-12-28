// swift-tools-version: 6.2
import PackageDescription

// Platform-independent targets build and test on Linux, where most build agents run.
// Anything that imports AppKit, ScreenCaptureKit or AVFoundation goes in a macOS-only target.
#if os(macOS)
let macOnly: [Target.Dependency] = ["OpenDiveMac"]
#else
let macOnly: [Target.Dependency] = []
#endif
var targets: [Target] = [
    .target(name: "OpenDiveCore"),
    // In-memory desktop, scripted model and the driver conformance suite, shared by every test target.
    .target(name: "OpenDiveTestKit", dependencies: ["OpenDiveCore", "OpenDiveVoice"]),
    .testTarget(name: "OpenDiveCoreTests", dependencies: ["OpenDiveCore", "OpenDiveTestKit"]),
    .target(name: "OpenDiveModels", dependencies: ["OpenDiveCore"]),
    // Listening and speaking without an engine: the contracts, when a sentence is over, and what is done at once.
    .target(name: "OpenDiveVoice", dependencies: ["OpenDiveCore"]),
    .testTarget(name: "OpenDiveVoiceTests", dependencies: ["OpenDiveVoice", "OpenDiveTestKit"]),
    // One session: memory, queue, instant commands and the engine behind the windows. No window code.
    .target(name: "OpenDiveSession", dependencies: ["OpenDiveCore", "OpenDiveModels", "OpenDiveVoice"]),
    .testTarget(name: "OpenDiveSessionTests", dependencies: ["OpenDiveSession", "OpenDiveTestKit"]),
    .testTarget(name: "OpenDiveModelsTests", dependencies: ["OpenDiveModels", "OpenDiveTestKit"], resources: [.copy("Recordings")]),
    // Drives a remote Linux desktop, so whole tasks can run without a Mac.
    .target(name: "OpenDiveRemote", dependencies: ["OpenDiveCore"], resources: [.embedInCode("desktop.py")]),
    .target(name: "OpenDiveEval", dependencies: ["OpenDiveCore"]),
    .testTarget(name: "OpenDiveEvalTests", dependencies: ["OpenDiveEval", "OpenDiveRemote", "OpenDiveTestKit"]),
    .executableTarget(name: "OpenDiveEvalCLI", dependencies: ["OpenDiveEval", "OpenDiveRemote", "OpenDiveModels"]),
    // The voice bake-off: the same recordings for every engine. On a Mac also with the one of macOS. Never shipped.
    .executableTarget(name: "OpenDiveVoiceBench", dependencies: ["OpenDiveCore", "OpenDiveVoice"] + macOnly, path: "eval/voice", exclude: ["commands.json", "speak.sh", "record.html", "sentences.py", "sentences.json", "early.py", "partials.json"]),
]
var products: [Product] = [
    .library(name: "OpenDiveCore", targets: ["OpenDiveCore"]),
    .executable(name: "opendive-eval", targets: ["OpenDiveEvalCLI"]),
]

#if os(macOS)
targets += [
    .target(name: "OpenDiveMac", dependencies: ["OpenDiveCore", "OpenDiveModels", "OpenDiveVoice"]),
    .target(name: "OpenDiveApp", dependencies: ["OpenDiveCore", "OpenDiveModels", "OpenDiveSession", "OpenDiveVoice", "OpenDiveMac"]),
    // Two lines. Everything is in the library, so that tests and the stage can use it too.
    .executableTarget(name: "OpenDiveLauncher", dependencies: ["OpenDiveApp"]),
    // Shows one window in one state for tests and pictures. Never shipped.
    .executableTarget(name: "OpenDiveStage", dependencies: ["OpenDiveApp", "OpenDiveTestKit"], path: "Fixtures/App"),
    // The Phase 2 gate: real tasks in real Mac apps, with a real model, judged by code. Never shipped.
    .executableTarget(name: "OpenDiveMacGate", dependencies: ["OpenDiveCore", "OpenDiveMac", "OpenDiveModels", "OpenDiveSession"], path: "eval/mac", exclude: ["form.py", "standin.py", "summary.py"]),
    // Saves screens of real apps for eval/divemac. Never shipped.
    .executableTarget(name: "OpenDiveRecorder", dependencies: ["OpenDiveCore", "OpenDiveMac"], path: "eval/divemac", exclude: ["README.md", "scenes.json", "questions.json", "content.py", "items.py", "actions.py"]),
    // A test app the Mac tests launch. Never shipped.
    .executableTarget(name: "OpenDiveFixture", path: "Fixtures/Mac"),
    .testTarget(name: "OpenDiveMacTests", dependencies: ["OpenDiveMac", "OpenDiveTestKit", "OpenDiveFixture"]),
]
targets.append(.testTarget(name: "OpenDiveAppTests", dependencies: ["OpenDiveApp", "OpenDiveMac", "OpenDiveTestKit", "OpenDiveFixture", "OpenDiveStage"]))
products.append(.executable(name: "OpenDiveLauncher", targets: ["OpenDiveLauncher"]))
#endif

// Swift 6.4 does not compile a file again when a type inside a type it uses has grown, and then reads the wrong memory: tests that
// crash or, worse, pass. So whatever a module imports is taken as changed when it is built anew.
for target in targets { target.swiftSettings = (target.swiftSettings ?? []) + [.unsafeFlags(["-disable-incremental-imports"])] }

let package = Package(
    name: "OpenDive",
    platforms: [.macOS(.v15)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v6]
)
