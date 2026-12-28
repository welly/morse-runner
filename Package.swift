// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MorseRunner",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RunnerCore", targets: ["RunnerCore"]),
        .executable(name: "MorseRunnerApp", targets: ["MorseRunnerApp"]),
        .executable(name: "runnersim", targets: ["runnersim"]),
    ],
    targets: [
        // The simulator, with no UI: callers, pile-up, sound, contests, log, and what the keys do.
        .target(name: "RunnerCore"),
        // The Mac app: audio output and the window.
        .executableTarget(name: "MorseRunnerApp", dependencies: ["RunnerCore"]),
        // Command-line tool: an automatic operator works a contest, printing the log and writing a WAV file.
        .executableTarget(name: "runnersim", dependencies: ["RunnerCore"]),
        .testTarget(name: "RunnerCoreTests", dependencies: ["RunnerCore"]),
    ],
    swiftLanguageModes: [.v5]
)
