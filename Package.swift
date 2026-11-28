// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Underlid",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic (no AppKit), covered by the tests.
        .target(name: "UnderlidCore"),
        .executableTarget(name: "Underlid", dependencies: ["UnderlidCore"]),
        .testTarget(name: "UnderlidCoreTests", dependencies: ["UnderlidCore"]),
    ]
)
