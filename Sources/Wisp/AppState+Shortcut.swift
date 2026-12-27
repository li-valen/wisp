extension AppState {
    /// Turns the shortcut on. Its keys can change while Wisp runs, and what they do stays the same.
    func connectShortcut() {
        gate.hotkey.onPress = { [weak self] in self?.beginListening() }
        gate.hotkey.onRelease = { [weak self] in self?.finishListening() }
        gate.hotkey.onInterrupt = { [weak self] in self?.abandonListening() }
        gate.hotkey.onTap = { [weak self] in self?.noteTap(from: $0.lowerBound, to: $0.upperBound) }
        gate.onLock = { [weak self] in
            self?.shortcuts.cancel()
            self?.cancel()
        }
        gate.open()
    }

    var gate: HotkeyGate { shortcuts.gate }

    /// Two quick taps open the panel, because the icon in the menu bar can be hidden.
    func noteTap(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) {
        if shortcuts.isSecondTap(from: start, to: end) { onDoublePress?() }
    }
}
