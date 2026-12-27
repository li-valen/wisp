// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wisp",
    platforms: [.macOS("14.2")],
    dependencies: [
        // Exact on purpose: Sources/Wisp/Voice/VoiceFileList.swift lists the model files that this version loads.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8"),
    ],
    targets: [
        .target(name: "WispCore"),
        .executableTarget(name: "Wisp", dependencies: ["WispCore", .product(name: "FluidAudio", package: "FluidAudio")]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispTests", dependencies: ["Wisp", "WispCore"], resources: [.copy("Fixtures")]),
    ]
)
