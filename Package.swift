// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BetterAutocorrect",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AutocorrectCore", targets: ["AutocorrectCore"]),
        .executable(name: "autocorrect-benchmark", targets: ["AutocorrectBenchmark"])
    ],
    targets: [
        .target(name: "AutocorrectCore"),
        .testTarget(name: "AutocorrectCoreTests", dependencies: ["AutocorrectCore"]),
        .target(name: "BenchmarkSupport", dependencies: ["AutocorrectCore"], resources: [.process("Resources")]),
        .executableTarget(name: "AutocorrectBenchmark", dependencies: ["BenchmarkSupport", "AutocorrectCore"]),
        .testTarget(name: "BenchmarkSupportTests", dependencies: ["BenchmarkSupport", "AutocorrectCore"])
    ]
)
