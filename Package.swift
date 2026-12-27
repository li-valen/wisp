// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispMath",
    platforms: [.macOS("14.2")],
    dependencies: [.package(url: "https://github.com/mgriebling/SwiftMath", exact: "1.8.1")],
    targets: [
    ]
)
