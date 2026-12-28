import CoreGraphics

/// What Escape does when Wisp gets it. One press does one thing, the first of these that there is:
///
/// 1. The list of questions or the shelf closes. The panel is asked before anything here, because it has the keyboard: it drops a talk, and then closes.
/// 2. Wisp falls silent, spoken or written, the marks of that answer go, and what moves on a board ends on its finished picture. All of that with one
///    press, because whoever wants quiet wants it from all of it. A second press right after it does nothing more.
/// 3. The dark around a spotlight goes, which lies over all the rest.
/// 4. The board under the pointer closes, or else the newest that is not pinned.
/// 5. The newest marks go: those of the last answer, or what was kept last.
///
/// While a task runs, all of it belongs to the app in front, and pressed twice it stops the task. While Wisp is still thinking about what was asked, the
/// first press does what it always does, and a second one within a second ends the question instead of closing anything more.
extension Drawings {
    /// - Parameter hovered: The board under the pointer.
    func escape(over hovered: OpenBoard.ID?, after last: SilencingEsc) -> SilencingEsc {
        guard !closesShelf() else { return last }
        if last.isSecond(), onGivingUp() { return SilencingEsc().pressed(hasSilenced: true).next }
        // An answer that is still thought about, or that waits, goes on, and its steps come with their words as ever.
        let hasStopped = answer.isRunning || isPaused ? motion.endMoving() : motion.quiet()
        let press = last.pressed(hasSilenced: onSilence() || hasStopped)
        guard press.closes else { return press.next }
        if isDark {
            lightUp()
            return press.next
        }
        if let id = hovered ?? boards.last(where: { !$0.isPinned })?.id { close(id) } else { wipeNewest() }
        return press.next
    }
}
