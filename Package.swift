// swift-tools-version: 6.4
import PackageDescription

let isolated: [SwiftSetting] = [.defaultIsolation(MainActor.self)]
let kit: Target.Dependency = .product(name: "HQKit", package: "HQKit")
let kitTestSupport: Target.Dependency = .product(name: "HQKitTestSupport", package: "HQKit")
let files: Target.Dependency = .product(name: "HQFiles", package: "HQKit")

let package = Package(
    name: "HQ",
    platforms: [.macOS(.v27)],
    // Model, rules and parsing with no UI, so tests run without the app: swift test --package-path HQKit.
    dependencies: [.package(path: "HQKit")],
    targets: [
        // The app: everything but its tests. find.js goes into the app's resources (build.sh).
        .target(name: "HQCore", dependencies: [kit, files], exclude: ["Web/Find/find.js"], swiftSettings: isolated),
        // The self-test, the UI test, snapshots, the seed, perf runs and the galleries: in the test copy only.
        .target(name: "HQTesting", dependencies: ["HQCore", kit, files, kitTestSupport], swiftSettings: isolated),
        // The user's HQ (./build.sh), with no test code.
        .executableTarget(name: "HQ", dependencies: ["HQCore"], swiftSettings: isolated),
        // The test copy (./build.sh --dev): HQCore built with -enable-testing, and HQTesting.
        .executableTarget(name: "HQDev", dependencies: ["HQCore", "HQTesting"], swiftSettings: isolated),
    ]
)
