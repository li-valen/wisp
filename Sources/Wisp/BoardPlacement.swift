import AppKit
import WispCanvas
import WispCore

/// A display as Wisp's windows see it, in AppKit global coordinates.
struct Display: Equatable, Sendable {
    let frame: CGRect
    /// The part without the menu bar and the Dock.
    let visibleFrame: CGRect
    /// How far the camera reaches down from the upper edge. 0 on most displays.
    var notch: CGFloat = 0

    @MainActor
    static func all() -> [Display] {
        NSScreen.screens.map { Display(frame: $0.frame, visibleFrame: $0.visibleFrame, notch: $0.safeAreaInsets.top) }
    }
}

/// Finds a place for a board that leaves what is being talked about in view. Everything is in AppKit global coordinates.
struct BoardPlacement {
    /// What a board may cover, the display with the pointer first.
    let rooms: [CGRect]
    /// What it should not cover: marks, the pointer, other boards.
    let keepClear: [CGRect]
    /// How much there is to read under a frame. A letter has about ten.
    let busy: (CGRect) -> CGFloat

    private static let margin: CGFloat = 24
    /// A place is only better than an earlier one if it hides a line less.
    private static let line: CGFloat = 400

    init(displays: [Display], keepClear: [CGRect], busy: @escaping (CGRect) -> CGFloat = { _ in 0 }) {
        rooms = displays.map(Self.room)
        (self.keepClear, self.busy) = (keepClear, busy)
    }

    static func room(of display: Display) -> CGRect { display.visibleFrame.insetBy(dx: margin, dy: margin) }

    /// Where a new board opens: in a clear spot, or else where it covers least.
    func opening(for size: CGSize, upTo reserve: CGSize) -> CGRect? {
        clearOpening(for: size, upTo: reserve) ?? rooms.first.map { leastCovering(size, in: $0) }
    }

    /// Where a new board covers nothing. It grows to the right and down, so there should be a place for what it may become.
    /// Another display is only used when the one with the pointer has no place at all.
    func clearOpening(for size: CGSize, upTo reserve: CGSize) -> CGRect? {
        let most = CGSize(width: max(size.width, reserve.width), height: max(size.height, reserve.height))
        let (home, others) = (rooms.prefix(1), rooms.dropFirst())
        let spot = clearSpot(for: most, in: home) ?? clearSpot(for: size, in: home)
            ?? clearSpot(for: most, in: others) ?? clearSpot(for: size, in: others)
        return spot.map { CGRect(x: $0.minX, y: $0.maxY - size.height, width: size.width, height: size.height) }
    }

    /// The place of a board whose size changed, or that something new may be under. Its top left corner stays, unless the board
    /// would leave the screen or cover what it should not. One that the user moved is only kept on the screen.
    /// - Parameter mayLeave: Whether it may go to another display. Not while it grows, or it would jump about.
    func resized(_ frame: CGRect, to size: CGSize, isHandPlaced: Bool, mayLeave: Bool = false) -> CGRect {
        guard let room = room(around: frame) else { return frame }
        let same = CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
        let kept = same.moved(inside: room)
        guard !isHandPlaced, covered(by: kept) > 0 else { return kept }
        if let clear = clearSpot(for: size, in: mayLeave ? [room] + rooms.filter { $0 != room } : [room]) { return clear }
        let other = leastCovering(size, in: room)
        return covered(by: other) < covered(by: kept) / 2 ? other : kept
    }

    /// The room that holds most of a frame.
    func room(around frame: CGRect) -> CGRect? {
        rooms.max { $0.intersection(frame).area < $1.intersection(frame).area }
    }

    // MARK: - Spots

    /// Of all places that cover nothing of that, the one with the least to read under it. The first display with such a place counts.
    private func clearSpot(for size: CGSize, in rooms: some Sequence<CGRect>) -> CGRect? {
        rooms.lazy.compactMap { room in quietest((Self.spots(for: size, in: room) + Self.between(for: size, in: room)).filter { covered(by: $0) == 0 }) }.first
    }

    private func leastCovering(_ size: CGSize, in room: CGRect) -> CGRect {
        let spots = Self.spots(for: size, in: room), least = spots.map(covered).min() ?? 0
        return quietest(spots.filter { covered(by: $0) <= least }) ?? CGRect(center: room, size: size).moved(inside: room)
    }

    private func quietest(_ spots: [CGRect]) -> CGRect? {
        let words = spots.map { (busy($0) / Self.line).rounded(.down) }
        return zip(spots, words).first { $0.1 == words.min() }?.0
    }

    /// Along the edges, best first: the sides, then the corners, then the top and the bottom.
    private static func spots(for size: CGSize, in room: CGRect) -> [CGRect] {
        spots(for: size, in: room, [(1, 0.5), (0, 0.5), (1, 1), (0, 1), (1, 0), (0, 0), (0.5, 1), (0.5, 0)])
    }

    /// Those between these, where something that must stay in view leaves the others no room, or where there is less to read.
    private static func between(for size: CGSize, in room: CGRect) -> [CGRect] {
        spots(for: size, in: room, [0.25, 0.75].flatMap { [(1, $0), (0, $0), ($0, 1), ($0, 0)] })
    }

    /// - Parameter parts: How far to the right and up, from 0 to 1.
    private static func spots(for size: CGSize, in room: CGRect, _ parts: [(CGFloat, CGFloat)]) -> [CGRect] {
        guard size.width <= room.width, size.height <= room.height else { return [] }
        return parts.map { x, y in
            CGRect(origin: CGPoint(x: (room.minX + (room.width - size.width) * x).rounded(), y: (room.minY + (room.height - size.height) * y).rounded()), size: size)
        }
    }

    private func covered(by frame: CGRect) -> CGFloat {
        keepClear.reduce(0) { $0 + $1.intersection(frame).area }
    }
}

extension CGRect {
    var area: CGFloat { isNull || isInfinite ? 0 : width * height }

    init(center room: CGRect, size: CGSize) {
        self.init(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Moved as little as needed to be inside. What is too large keeps its top left corner inside.
    func moved(inside room: CGRect) -> CGRect {
        let x = max(room.minX, min(minX, room.maxX - width))
        let y = height > room.height ? room.maxY - height : max(room.minY, min(minY, room.maxY - height))
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }
}
