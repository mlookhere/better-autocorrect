// swift-tools-version: 6.0
import PackageDescription

// Scratch package assembled from exact development revisions by research-evaluation.yml.
// The shipping application does not depend on this executable.
let package = Package(
    name: "ResearchEvaluation",
    products: [.executable(name: "research-evaluation", targets: ["ResearchEvaluation"])],
    targets: [
        .target(name: "AutocorrectCore"),
        .target(name: "BenchmarkSupport", dependencies: ["AutocorrectCore"], resources: [.process("Resources")]),
        .executableTarget(name: "ResearchEvaluation", dependencies: ["AutocorrectCore", "BenchmarkSupport"]),
        .testTarget(name: "AutocorrectCoreTests", dependencies: ["AutocorrectCore"]),
        .testTarget(name: "BenchmarkSupportTests", dependencies: ["AutocorrectCore", "BenchmarkSupport"])
    ]
)
