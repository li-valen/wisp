import AppKit
import Combine

/// The windows of Wisp's besides its panel that can lie over a board, or under a written slip.
enum OwnWindow: Hashable {
    /// Before a risky step.
    case question
    case shelf, questions
    /// Under the menu bar, see `WorkSlip`.
    case work
    /// While it listens without a key, see `ListeningSlip`.
    case listening
}

/// Follows one of them, which the person can drag somewhere else.
@MainActor
final class WindowPlace {
    private let drawings: Drawings
    private let kind: OwnWindow
    private var moves: AnyCancellable?

    init(_ kind: OwnWindow, in drawings: Drawings) { (self.kind, self.drawings) = (kind, drawings) }

    /// Call it once the window is where it opens.
    func opened(_ window: NSWindow) {
        drawings.ownWindows[kind] = window.frame
        moves = NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: window).sink { [weak self, weak window] _ in
            guard let self, let window else { return }
            drawings.ownWindows[kind] = window.frame
        }
    }

    func closed() {
        moves = nil
        if drawings.ownWindows[kind] != nil { drawings.ownWindows[kind] = nil }
    }
}

extension Drawings {
    /// Everything of Wisp's that is no board. Nothing new is put there.
    var windowFrames: [CGRect] { [panelFrame()].compactMap { $0 } + ownWindows.values }
    func windowFrames(but kind: OwnWindow) -> [CGRect] { [panelFrame()].compactMap { $0 } + ownWindows.filter { $0.key != kind }.values }

    /// What still takes clicks while Wisp uses the mouse itself: the slip, for its Stop button. All others let them through, see `isLending`.
    var framesThatStop: [CGRect] { ownWindows[.work].map { [$0] } ?? [] }

    /// Whether something of Wisp's that takes clicks lies at one of these places.
    func covers(_ places: [CGPoint]) -> Bool {
        let own = boards.map(\.frame) + windowFrames
        return places.contains { place in own.contains { $0.contains(place) } }
    }
}
