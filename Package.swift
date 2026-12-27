// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wisp",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "WispCore"),
        .executableTarget(name: "Wisp", dependencies: ["WispCore"]),
        .testTarget(name: "WispCoreTests", dependencies: ["WispCore"]),
        .testTarget(name: "WispTests", dependencies: ["Wisp", "WispCore"], resources: [.copy("Fixtures")]),
    ]
)
