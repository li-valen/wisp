// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispCanvas",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "WispCanvas"),
        .executableTarget(name: "CanvasShots", dependencies: ["WispCanvas"]),
        .testTarget(name: "WispCanvasTests", dependencies: ["WispCanvas"]),
    ]
)
