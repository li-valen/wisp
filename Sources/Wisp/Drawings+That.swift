import AppKit
import WispCanvas

extension Drawings {
    // MARK: - The board that is meant

    var isPointerOnPanel: Bool { panelFrame().map { NSMouseInRect(pointer(), $0, false) } ?? false }

    /// A board that lies under the panel is not what they point at.
    var boardAtPointer: OpenBoard? { isPointerOnPanel ? nil : boards.last { $0.frame.contains(pointer()) } }
}
