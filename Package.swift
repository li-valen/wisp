// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LiveWatch",
    platforms: [.macOS("14.2")],
    products: [
        .library(name: "LiveWatchCore", targets: ["LiveWatchCore"]),
        .library(name: "LiveWatch", targets: ["LiveWatch"]),
    ],
    // The real package, not a copy, so that the protocols cannot drift apart. Never edited from here.
    dependencies: [.package(path: "../hands")],
    targets: [
        .target(name: "LiveWatchCore", dependencies: [.product(name: "WispHandsCore", package: "hands")]),
        .target(name: "LiveWatch", dependencies: ["LiveWatchCore"]),
        // Stand-ins for both test targets. Not a product.
        .target(name: "LiveWatchFakes", dependencies: ["LiveWatchCore"], path: "Tests/LiveWatchFakes"),
        .testTarget(name: "LiveWatchCoreTests", dependencies: ["LiveWatchCore", "LiveWatchFakes"]),
        .testTarget(name: "LiveWatchTests", dependencies: ["LiveWatch", "LiveWatchCore", "LiveWatchFakes"]),
    ]
)
