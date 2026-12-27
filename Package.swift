// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wisp",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "WispCore"),
        .target(name: "WispCanvas"),
        .executableTarget(name: "Wisp", dependencies: ["WispCore", "WispCanvas"]),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispTests", dependencies: ["Wisp", "WispCore", "WispCanvas"], resources: [.copy("Fixtures")]),
    ]
)
