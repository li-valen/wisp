import CoreGraphics
@testable import WispPlayer

/// A card that can be seen, without a window. What plays on a board only begins once there is one.
@MainActor
final class SeenCard: PlayerScreen {
    let isSeen = true
    let displayScale: CGFloat = 1

    func show(_: Plates) {}
    func show(_: Print) {}
    func clear() {}
}
