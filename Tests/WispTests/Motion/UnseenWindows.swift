import AppKit
import Combine
@testable import Wisp

/// The boards on the same cards and by the same announcements as in `DrawingWindows`, in panels that are made and never shown.
@MainActor
final class UnseenWindows {
    private let drawings: Drawings
    private var windows: [OpenBoard.ID: (panel: NSPanel, stage: BoardStage)] = [:]
    private var watching: Set<AnyCancellable> = []

    init(_ drawings: Drawings) {
        self.drawings = drawings
        drawings.$boards.sink { [weak self] in self?.show($0) }.store(in: &watching)
    }

    func card(_ id: OpenBoard.ID) -> BoardCard? { windows[id]?.stage.host.rootView }
    func layout() { windows.values.forEach { $0.stage.layoutSubtreeIfNeeded() } }

    func close() {
        watching = []
        windows.values.forEach { $0.panel.close() }
        windows = [:]
    }

    /// Looks again and again for so many seconds, until this is true.
    func waits(_ seconds: Double, until isDone: () -> Bool) async throws -> Bool {
        for _ in 0 ..< Int(seconds / 0.05) where !isDone() {
            layout()
            try await Task.sleep(for: .milliseconds(50))
        }
        return isDone()
    }

    private func show(_ open: [OpenBoard]) {
        for (id, window) in windows where !open.contains(where: { $0.id == id }) {
            window.panel.close()
            windows[id] = nil
        }
        for board in open {
            let card = BoardCard(board, in: drawings)
            if let known = windows[board.id] {
                known.stage.host.rootView = card
                continue
            }
            let stage = BoardStage(card), panel = NSPanel.clear(frame: board.frame, level: .board, isClickThrough: false)
            panel.contentView = stage
            panel.setFrame(board.frame, display: false)
            windows[board.id] = (panel, stage)
        }
    }
}
