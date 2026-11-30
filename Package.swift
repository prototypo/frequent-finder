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
    dependencies: [
        // The terminal inside the Deck. The one outside dependency: a terminal is too much to write here.
        // An exact version, so a build never takes in new outside code by itself.
        // 1.11.2 is the last version that builds with no more tools: from 1.12.0 the library has a Metal shader, and
        // that needs Apple's Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`) on every Mac that builds.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.11.2"),
    ],
    targets: [
        .target(name: "FFCore"),
        // The Kanban boards: the data, its rules, and the `pmt` command. It came from the OpenPMTools repository.
        .target(name: "PMTCore", dependencies: ["FFCore"]),
        .executableTarget(name: "ff", dependencies: ["FFCore"]),
        .executableTarget(name: "pmt", dependencies: ["FFCore", "PMTCore"]),
        .executableTarget(name: "FrequentFinder", dependencies: ["FFCore"], path: "Sources/FFApp"),
        .executableTarget(name: "FrequentFinderDeck", dependencies: ["FFCore", "PMTCore", .product(name: "SwiftTerm", package: "SwiftTerm")],
                          path: "Sources/FFDeck"),
        .testTarget(name: "FFCoreTests", dependencies: ["FFCore"]),
        .testTarget(name: "PMTCoreTests", dependencies: ["FFCore", "PMTCore"]),
    ],
    swiftLanguageModes: [.v5]
)
