import AppKit

/// What `StatusItem` does with the opening, a key, a click and the pointer. It is decided here, because no test may put an icon into the menu bar
/// or show the panel.
extension AppState {
    /// - Parameter show: Brings the window up. The cursor comes after that, because AppKit may pick the first field that it finds.
    func openPanel(_ show: () -> Void) {
        isPanelOpen = true
        show()
        typed.callCursor()
    }

    /// Escape, or Command and W. The panel stays while there is something smaller to leave: a talk, the choice of new keys, or a question
    /// that waits for a yes.
    func leavePanel(_ close: () -> Void) {
        if dropTalk() { return }
        if shortcuts.stage != .resting || rows.question != nil { dropSmallQuestions() } else { close() }
    }

    /// Nothing of it may wait where nobody sees it: while new keys are pressed, the shortcut is off.
    func dropSmallQuestions() {
        shortcuts.cancel()
        if rows.question != nil { rows.question = nil }
    }

    /// Whether a click outside of the panel closes it. Not while somebody talks who has clicked the microphone in it, and not during setup, which
    /// sends the user to System Settings and back. A click on the icon belongs to the icon, which would open the panel again if it closed here.
    func closesPanel(clickAt place: CGPoint, icon: CGRect?) -> Bool {
        canAsk && !isWaitingForUser && !isTalking && icon?.contains(place) != true
    }
}

extension PanelPlace {
    /// Under the icon, or without one on the display that had the pointer when the panel opened. Nil only without any display.
    /// - Parameter displays: The one with the menu bar first.
    init?(on displays: [Display], icon: CGRect?, openedAt pointer: CGPoint) {
        let isMeant = { (display: Display) in
            // At the very top the pointer still counts, because that is where the menu bar is.
            icon.map { display.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? NSMouseInRect(pointer, display.frame, false)
        }
        guard let display = displays.first(where: isMeant) ?? displays.first else { return nil }
        self.init(area: display.visibleFrame, icon: icon)
    }
}
