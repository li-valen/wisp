// swift-tools-version: 5.10
import PackageDescription

// Not part of the app. Wisp's own reflexes play made-up pages in a Chrome without a window: see play.py. The other targets are links to the app's.
let package = Package(name: "Arena", platforms: [.macOS("14.2")], targets: [
    .target(name: "WispCore"),
    .target(name: "HeadStartCore"),
    .target(name: "WispHandsCore", dependencies: ["WispCore", "HeadStartCore"]),
    .target(name: "LiveWatchCore", dependencies: ["WispHandsCore"]),
    .target(name: "ReflexCore", dependencies: ["LiveWatchCore", "WispHandsCore"]),
    .executableTarget(name: "Arena", dependencies: ["ReflexCore", "LiveWatchCore", "WispHandsCore", "WispCore"]),
])
