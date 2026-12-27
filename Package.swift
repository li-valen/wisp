// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispCanvas",
    platforms: [.macOS("14.2")],
    products: [.library(name: "WispCanvas", targets: ["WispCanvas"])],
    dependencies: [.package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1")],
    targets: [
        // Typesets LaTeX. Knows nothing about boards or pens.
        .target(name: "WispMath", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        // The ink engine, the stream, and in Math/ the two boards made of math.
        .target(name: "WispCanvas", dependencies: ["WispMath"]),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .executableTarget(name: "MathShots", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispMathTests", dependencies: ["WispMath"]),
        .testTarget(name: "MathBoardTests", dependencies: ["WispCanvas", "WispMath"]),
        // The engine's own.
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
    ]
)
