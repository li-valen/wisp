// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wisp",
    platforms: [.macOS("14.2")],
    // Pinned, and reviewed at this version: see THIRD_PARTY.md.
    dependencies: [
        // Exact on purpose: Sources/Wisp/Voice/VoiceFileList.swift lists the model files that this version loads.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8"),
        .package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1")],
    targets: [
        .target(name: "WispCore"),
        .target(name: "WispMath", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .target(name: "WispCanvas", dependencies: ["WispMath"]),
        .target(name: "WispHandsCore", dependencies: ["WispCore"]),
        .target(name: "WispHands", dependencies: ["WispHandsCore"]),
        .executableTarget(name: "Wisp", dependencies: [
            .product(name: "FluidAudio", package: "FluidAudio"), "WispCore", "WispCanvas", "WispMath", "WispHandsCore", "WispHands",
        ]),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .executableTarget(name: "MathShots", dependencies: ["WispCanvas", "WispMath"]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispMathTests", dependencies: ["WispMath"]),
        .testTarget(name: "MathBoardTests", dependencies: ["WispCanvas", "WispMath"]),
        .testTarget(name: "WispHandsCoreTests", dependencies: ["WispHandsCore"]),
        .testTarget(name: "WispHandsTests", dependencies: ["WispHands", "WispHandsCore"]),
        .testTarget(name: "WispTests", dependencies: ["Wisp", "WispCore", "WispCanvas", "WispHandsCore"], resources: [.copy("Fixtures")]),
    ]
)
