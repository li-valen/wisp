// swift-tools-version: 5.10
import PackageDescription

let strict: [SwiftSetting] = [.enableExperimentalFeature("StrictConcurrency")]

let package = Package(
    name: "HeadStart",
    platforms: [.macOS("14.2")],
    products: [
        .library(name: "HeadStartCore", targets: ["HeadStartCore"]),
        .library(name: "HeadStartMac", targets: ["HeadStartMac"]),
    ],
    targets: [
        .target(name: "HeadStartCore", swiftSettings: strict),
        .target(name: "HeadStartMac", dependencies: ["HeadStartCore"], swiftSettings: strict),
        // A clock that is moved by hand, and stand-ins for the Mac and Claude. Not part of a product.
        .target(name: "HeadStartFakes", dependencies: ["HeadStartCore"], swiftSettings: strict),
        .executableTarget(
            name: "HeadStartSimulation", dependencies: ["HeadStartCore", "HeadStartFakes"], swiftSettings: strict
        ),
        .testTarget(
            name: "HeadStartCoreTests", dependencies: ["HeadStartCore", "HeadStartFakes"], swiftSettings: strict
        ),
        .testTarget(
            name: "HeadStartMacTests", dependencies: ["HeadStartMac", "HeadStartCore", "HeadStartFakes"], swiftSettings: strict
        ),
    ]
)
