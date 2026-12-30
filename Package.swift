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
        // Turns recorded speech into text on this Mac. For Wisp, and for the bench that measures it.
        .target(name: "WispEars", dependencies: [.product(name: "FluidAudio", package: "FluidAudio"), "WispCore"]),
        .target(name: "WispMath", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .target(name: "WispCanvas", dependencies: ["WispMath"]),
        // Boards with numbers on them, which can move: what they are, who draws them, who plays them, and films of them.
        .target(name: "WispVisuals", dependencies: ["WispCanvas", "WispMath"]),
        .target(name: "WispPlots", dependencies: ["WispVisuals", "WispCanvas"]),
        .target(name: "WispLinear", dependencies: ["WispVisuals", "WispCanvas"]),
        .target(name: "WispSketch", dependencies: ["WispVisuals", "WispCanvas"]),
        .target(name: "WispPlayer", dependencies: ["WispVisuals", "WispCanvas"]),
        .target(name: "WispVideo", dependencies: ["WispVisuals", "WispCanvas"]),
        // Things that one can turn by hand, drawn by the same pen.
        .target(name: "WispModels", dependencies: ["WispCanvas"]),
        .target(name: "WispHandsCore", dependencies: ["WispCore", "HeadStartCore"]),
        .target(name: "WispHands", dependencies: ["WispHandsCore"]),
        // What stand-ins for the hands do not need, for the tests, not in the app.
        .target(name: "WispHandsFakes", dependencies: ["WispHandsCore"], path: "Tests/WispHandsFakes"),
        .target(name: "HeadStartCore"),
        .target(name: "HeadStartMac", dependencies: ["HeadStartCore"]),
        // A made-up Mac and Claude with a clock that a test moves by hand, for the tests and the simulation.
        .target(name: "HeadStartFakes", dependencies: ["HeadStartCore"]),
        .target(name: "LiveWatchCore", dependencies: ["WispHandsCore"]),
        // What Claude writes for things that go too fast to look each time, carried out against live pictures. Knows no Mac.
        .target(name: "ReflexCore", dependencies: ["LiveWatchCore", "WispHandsCore"]),
        // The live pictures, Apple's recognizer and the page itself for it.
        .target(name: "ReflexMac", dependencies: ["ReflexCore", "LiveWatchCore", "WispHands", "WispHandsCore"]),
        // How other programs of this user reach a running Wisp: no app code, because `Wisp --mcp` is only this.
        .target(name: "WispDoor"),
        .target(name: "LiveWatch", dependencies: ["LiveWatchCore"]),
        // A made-up feed and a clock for the tests, not in the app.
        .target(name: "LiveWatchFakes", dependencies: ["LiveWatchCore", "WispHandsFakes"], path: "Tests/LiveWatchFakes"),
        .executableTarget(name: "Wisp", dependencies: [
            .product(name: "FluidAudio", package: "FluidAudio"), "WispCore", "WispEars", "WispCanvas", "WispMath", "WispHandsCore", "WispHands",
            "HeadStartCore", "HeadStartMac", "LiveWatchCore", "LiveWatch", "WispDoor", "WispVisuals", "WispPlots", "WispLinear", "WispSketch",
            "WispPlayer", "WispVideo", "ReflexCore", "ReflexMac",
        ]),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .executableTarget(name: "MathShots", dependencies: ["WispCanvas", "WispMath"]),
        // Runs Apple's recognizer and Parakeet over the same recordings. Not in the app.
        .executableTarget(name: "EarsBench", dependencies: [
            .product(name: "FluidAudio", package: "FluidAudio"), "WispEars", "WispCore", "HeadStartCore", "WispHandsCore",
        ]),
        .executableTarget(name: "ModelShots", dependencies: ["WispModels", "WispCanvas"]),
        .executableTarget(name: "HeadStartSimulation", dependencies: ["HeadStartCore", "HeadStartFakes"]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispEarsTests", dependencies: ["WispEars", "WispCore"]),
        .testTarget(name: "EarsBenchTests", dependencies: ["EarsBench"]),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispMathTests", dependencies: ["WispMath"]),
        .testTarget(name: "MathBoardTests", dependencies: ["WispCanvas", "WispMath"]),
        .testTarget(name: "WispVisualsTests", dependencies: ["WispVisuals", "WispCanvas"]),
        .testTarget(name: "WispPlotsTests", dependencies: ["WispPlots", "WispVisuals"]),
        .testTarget(name: "WispLinearTests", dependencies: ["WispLinear", "WispVisuals"]),
        .testTarget(name: "WispSketchTests", dependencies: ["WispSketch", "WispVisuals"]),
        .testTarget(name: "WispPlayerTests", dependencies: ["WispPlayer", "WispVisuals", "WispPlots", "WispLinear", "WispSketch"]),
        .testTarget(name: "WispVideoTests", dependencies: ["WispVideo", "WispVisuals"]),
        .testTarget(name: "WispModelsTests", dependencies: ["WispModels", "WispCanvas"]),
        .testTarget(name: "WispHandsCoreTests", dependencies: ["WispHandsCore", "WispHandsFakes"]),
        .testTarget(name: "WispHandsTests", dependencies: ["WispHands", "WispHandsCore", "WispHandsFakes", "LiveWatchCore", "LiveWatchFakes"]),
        .testTarget(name: "HeadStartCoreTests", dependencies: ["HeadStartCore", "HeadStartFakes"]),
        .testTarget(name: "HeadStartMacTests", dependencies: ["HeadStartMac", "HeadStartCore", "HeadStartFakes"]),
        .testTarget(name: "LiveWatchCoreTests", dependencies: ["LiveWatchCore", "LiveWatchFakes", "HeadStartCore", "WispHandsFakes"]),
        .testTarget(name: "LiveWatchTests", dependencies: ["LiveWatch", "LiveWatchCore", "LiveWatchFakes", "WispHands", "WispHandsFakes"]),
        .testTarget(name: "ReflexCoreTests", dependencies: ["ReflexCore", "LiveWatchCore", "WispHandsCore"], exclude: ["Solving/Fixtures"]),
        .testTarget(name: "ReflexMacTests", dependencies: ["ReflexMac", "ReflexCore", "LiveWatchCore", "WispHands", "WispHandsCore", "WispHandsFakes"], resources: [.copy("Pages")]),
        .testTarget(name: "WispDoorTests", dependencies: ["WispDoor"]),
        .testTarget(name: "WispTests", dependencies: [
            "Wisp", "WispCore", "WispCanvas", "WispHandsCore", "HeadStartCore", "HeadStartMac", "LiveWatchCore", "LiveWatchFakes", "WispHandsFakes",
            "WispDoor", "WispVisuals", "WispPlayer", "WispVideo",
        ], resources: [.copy("Fixtures")]),
    ]
)
