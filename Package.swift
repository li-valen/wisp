// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wisp",
    platforms: [.macOS("14.2")],
    // The only package. Pinned, and reviewed at this version: see THIRD_PARTY.md.
    dependencies: [.package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1")],
    targets: [
        .target(name: "WispCore"),
        .target(name: "WispMath", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .target(name: "WispCanvas", dependencies: ["WispMath"]),
        .executableTarget(name: "Wisp", dependencies: ["WispCore", "WispCanvas", "WispMath"]),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .executableTarget(name: "MathShots", dependencies: ["WispCanvas", "WispMath"]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispMathTests", dependencies: ["WispMath"]),
        .testTarget(name: "MathBoardTests", dependencies: ["WispCanvas", "WispMath"]),
        .testTarget(name: "WispTests", dependencies: ["Wisp", "WispCore", "WispCanvas"], resources: [.copy("Fixtures")]),
    ]
)
