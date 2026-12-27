// swift-tools-version: 5.10
import PackageDescription

/// The stream side of the canvas. The target keeps the name `WispCanvas`, so its files replace those of the same name.
let package = Package(
    name: "WispMathProtocol",
    platforms: [.macOS("14.2")],
    products: [.library(name: "WispCanvas", targets: ["WispCanvas"])],
    targets: [
        .target(name: "WispCanvas"),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
    ]
)
