import CoreGraphics

/// What Escape does when Wisp gets it. One press does one thing, the first of these that there is:
///
/// 1. The list of questions or the shelf closes. The panel is asked before anything here, because it has the keyboard: it drops a talk, and then closes.
/// 2. Wisp falls silent, spoken or written, and the marks of that answer go. A second press right after it does nothing more.
/// 3. The board under the pointer closes, or else the newest that is not pinned.
/// 4. The newest marks go: those of the last answer, or what was kept last.
///
/// While a task runs, all of it belongs to the app in front, and pressed twice it stops the task.
extension Drawings {
    /// - Parameter hovered: The board under the pointer.
    func escape(over hovered: OpenBoard.ID?, after last: SilencingEsc) -> SilencingEsc {
        guard !closesShelf() else { return last }
        let press = last.pressed(hasSilenced: onSilence())
        guard press.closes else { return press.next }
        if let id = hovered ?? boards.last(where: { !$0.isPinned })?.id { close(id) } else { wipeNewest() }
        return press.next
    }
}
