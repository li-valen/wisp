import AppKit

// MARK: - The panel over them

extension Drawings {
    /// No picture shows the panel, so the pointer on it is on nothing.
    var isPointerOnPanel: Bool { panelFrame().map { NSMouseInRect(pointer(), $0, false) } ?? false }
    /// Not one that the panel covers.
    var boardAtPointer: OpenBoard? { isPointerOnPanel ? nil : boards.last { $0.frame.contains(pointer()) } }
}
