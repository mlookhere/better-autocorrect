// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BetterAutocorrect",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "AutocorrectCore", targets: ["AutocorrectCore"])],
    targets: [
        .target(name: "AutocorrectCore"),
        .testTarget(name: "AutocorrectCoreTests", dependencies: ["AutocorrectCore"])
    ]
)
