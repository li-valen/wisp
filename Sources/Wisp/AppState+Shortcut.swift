extension AppState {
    /// Turns the shortcut on. Its keys can change while Wisp runs, and what they do stays the same.
    func connectShortcut() {
        gate.hotkey.onPress = { [weak self] in
            self?.shortcutGoesDown()
            self?.beginListening()
        }
        gate.hotkey.onRelease = { [weak self] in self?.finishListening() }
        gate.hotkey.onInterrupt = { [weak self] in if self?.isTalking == false { self?.abandonListening() } }
        gate.hotkey.onTap = { [weak self] in
            self?.shortcutGoesDown()
            if self?.endTalk() == false { self?.noteTap(from: $0.lowerBound, to: $0.upperBound) }
        }
        gate.onLock = { [weak self] in
            self?.shortcuts.cancel()
            self?.endHandsFree()
            self?.macWasLocked()
        }
        gate.onSleep = { [weak self] in
            self?.endHandsFree()
            self?.dropTalk()
        }
        shortcuts.onChange = { [weak self] in self?.shortcutChanged() }
        permissions.isAccessibilityNeeded = shortcuts.shortcut.key == nil
        gate.open()
    }

    /// An ordinary key comes from macOS itself, so then nothing needs Accessibility.
    private func shortcutChanged() {
        permissions.isAccessibilityNeeded = shortcuts.shortcut.key == nil
        refreshSetup()
    }

    var gate: HotkeyGate { shortcuts.gate }
    /// While the user is probably in System Settings, a click there does not close the panel.
    var isWaitingForUser: Bool { permissions.isWaitingForUser || shortcuts.isWaitingForUser || ears.isWaitingForUser }

    /// Two quick taps open the panel, and three begin hands-free, see AppState+HandsFree.swift.
    func noteTap(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) {
        let count = shortcuts.tapsInARow(from: start, to: end, isAwaited: handsFree.isThirdAwaited)
        handsFree.isThirdAwaited = false
        guard count > 0 else { return }
        if isHandsFree {
            shortcuts.tapIsSpent()
            return tapInHandsFree()
        }
        if count == 2 { opensPanelSoon() } else if count == 3 { startHandsFree() }
    }
}
