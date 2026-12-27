// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispDiagram",
    platforms: [.macOS("14.2")],
    products: [.library(name: "WispDiagram", targets: ["WispDiagram"])],
    targets: [
        .target(name: "WispDiagram"),
        .target(name: "DiagramFixtures", dependencies: ["WispDiagram"]),
        .executableTarget(name: "DiagramShots", dependencies: ["WispDiagram", "DiagramFixtures"]),
        .testTarget(name: "WispDiagramTests", dependencies: ["WispDiagram", "DiagramFixtures"]),
    ]
)
