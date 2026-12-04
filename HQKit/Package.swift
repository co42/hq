// swift-tools-version: 6.4
import PackageDescription

// The model, its rules and parsing, with no UI and no disk (HQFiles reads it): its tests run in a second, without building the app.
let package = Package(
    name: "HQKit",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "HQKit", targets: ["HQKit"]),
        // What HQ reads from the disk and the kernel: Claude Code's files and processes, git checkouts, a published page.
        .library(name: "HQFiles", targets: ["HQFiles"]),
        // Fixtures for HQKit's tests and the test copy, never in the user's HQ.
        .library(name: "HQKitTestSupport", targets: ["HQKitTestSupport"]),
    ],
    targets: [
        .target(name: "HQKit"),
        .target(name: "HQFiles", dependencies: ["HQKit"]),
        .target(name: "HQKitTestSupport"),
        .testTarget(name: "HQKitTests", dependencies: ["HQKit", "HQFiles", "HQKitTestSupport"]),
    ]
)
