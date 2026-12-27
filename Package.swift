// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WispHands",
    platforms: [.macOS("14.2")],
    products: [
        .library(name: "WispHandsCore", targets: ["WispHandsCore"]),
        .library(name: "WispHands", targets: ["WispHands"]),
    ],
    targets: [
        .target(name: "WispHandsCore"),
        .target(name: "WispHands", dependencies: ["WispHandsCore"]),
        .testTarget(name: "WispHandsCoreTests", dependencies: ["WispHandsCore"]),
        .testTarget(name: "WispHandsTests", dependencies: ["WispHands", "WispHandsCore"]),
    ]
)
