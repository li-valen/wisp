// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispMath",
    platforms: [.macOS("14.2")],
    products: [.library(name: "WispMath", targets: ["WispMath"])],
    dependencies: [.package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1")],
    targets: [
        .target(name: "WispMath", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .executableTarget(name: "MathShots", dependencies: ["WispMath"]),
        .testTarget(name: "WispMathTests", dependencies: ["WispMath"]),
    ]
)
