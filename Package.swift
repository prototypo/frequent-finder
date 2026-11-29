// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FrequentFinder",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FFCore", targets: ["FFCore"]),
        .library(name: "PMTCore", targets: ["PMTCore"]),
        .executable(name: "ff", targets: ["ff"]),
        .executable(name: "pmt", targets: ["pmt"]),
        .executable(name: "FrequentFinder", targets: ["FrequentFinder"]),
        .executable(name: "FrequentFinderDeck", targets: ["FrequentFinderDeck"]),
    ],
    targets: [
        .target(name: "FFCore"),
        // The Kanban boards: the data, its rules, and the `pmt` command. It came from the OpenPMTools repository.
        .target(name: "PMTCore", dependencies: ["FFCore"]),
        .executableTarget(name: "ff", dependencies: ["FFCore"]),
        .executableTarget(name: "pmt", dependencies: ["FFCore", "PMTCore"]),
        .executableTarget(name: "FrequentFinder", dependencies: ["FFCore"], path: "Sources/FFApp"),
        .executableTarget(name: "FrequentFinderDeck", dependencies: ["FFCore", "PMTCore"], path: "Sources/FFDeck"),
        .testTarget(name: "FFCoreTests", dependencies: ["FFCore"]),
        .testTarget(name: "PMTCoreTests", dependencies: ["FFCore", "PMTCore"]),
    ],
    swiftLanguageModes: [.v5]
)
