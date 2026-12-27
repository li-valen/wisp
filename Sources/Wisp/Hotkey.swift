import AppKit
import WispCore

/// Watches for the shortcut anywhere in the system. For modifiers it hears their changes, and to tell a question from another
/// app's shortcut, it compares the system's count of key presses, which is only a number. With keys that change what a click
/// does, such as right Option, clicks and drags count, too. For an ordinary key it hears that one key. Wisp never sees what is
/// typed or clicked.
///
/// Every `onPress` is followed by exactly one `onRelease` or one `onInterrupt`, even if the system disables the tap,
/// another app turns on secure input, or `stop()` is called while the keys are down.
@MainActor
final class Hotkey {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// The hold was not a question: another key or a click joined in, or the shortcut was turned off.
    var onInterrupt: (() -> Void)?
    /// A single modifier was down too briefly to count as a hold. Two such taps still open the panel.
    var onTap: ((ClosedRange<ContinuousClock.Instant>) -> Void)?

    private static let holdCheckInterval: TimeInterval = 0.2

    private(set) var shortcut: TalkShortcut
    private let keyboard: Keyboard
    private lazy var watch = makeWatch()
    private var chord: ChordState
    /// Set while the registered key is down.
    private var key = KeyHold.up
    private var holdCheck: Timer?

    private enum KeyHold { case up, down, seenDown }

    init(_ shortcut: TalkShortcut, keyboard: Keyboard) {
        self.shortcut = shortcut
        self.keyboard = keyboard
        chord = ChordState(for: shortcut)
    }

    deinit { holdCheck?.invalidate() }

    /// Returns false when the app may not listen yet, or does not get the key. It never prompts, and calling it again while
    /// running changes nothing, so it is safe to call from a permission poll.
    func start() -> Bool {
        if watch.isRunning { return true }
        stop()  // macOS may have ended it in the middle of a hold
        return watch.start()
    }

    func stop() {
        watch.stop()
        let wasPressed = chord.isPressed || key != .up
        (chord, key) = (ChordState(for: shortcut), .up)
        planCheck()
        if wasPressed { onInterrupt?() }
    }

    /// Changes the keys. Call `start()` to listen for them.
    func use(_ next: TalkShortcut) {
        stop()
        shortcut = next
        chord = ChordState(for: next)
        watch = makeWatch()
    }

    private func makeWatch() -> any KeyWatch {
        guard let stroke = shortcut.stroke else {
            return keyboard.watchModifiers { [weak self] flags in
                guard let self else { return }
                self.apply(flags ?? self.keyboard.sessionFlags())
            }
        }
        return RegisteredKey(stroke, register: keyboard.register) { [weak self] in self?.keyChanged(isDown: $0) }
    }

    // MARK: - Holding

    private func apply(_ flags: CGEventFlags) {
        let clicks = shortcut.changesClicks ? keyboard.mouseUse() : 0
        let (next, change) = chord.updated(with: flags, keyPresses: keyboard.keyPressesByHand() &+ clicks, at: keyboard.now())
        chord = next
        planCheck()
        switch change {
        case .pressed: onPress?()
        case .released: onRelease?()
        case .interrupted: onInterrupt?()
        case nil: if let tap = next.tap { onTap?(tap) }
        }
    }

    /// The repeats of the key do not count, and neither do other keys: the app in front may be typed in meanwhile.
    private func keyChanged(isDown: Bool) {
        guard isDown == (key == .up) else { return }
        key = isDown ? .down : .up
        planCheck()
        if isDown { onPress?() } else { onRelease?() }
    }

    /// Modifiers are reported without other keys and, during secure input, without the release. Both would leave the
    /// microphone on, so look now and then while the keys are down. A single modifier also begins to count without news.
    private func planCheck() {
        let isHeld = chord.isPressed || key != .up
        if isHeld, holdCheck?.timeInterval == Self.holdCheckInterval { return }
        holdCheck?.invalidate()
        holdCheck = nil
        let wait = chord.settlesAt.map { max(keyboard.now().duration(to: $0) / .seconds(1), 0) }
        guard let interval = isHeld ? Self.holdCheckInterval : wait else { return }
        let timer = Timer(timeInterval: interval, repeats: isHeld) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHold() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdCheck = timer
    }

    /// Looks at the keyboard as it is now.
    func checkHold() {
        if let stroke = shortcut.stroke { return checkKey(stroke.code) }
        let session = keyboard.sessionFlags()
        let areKeysUp = !chord.isHeld(in: session) && !chord.isHeld(in: keyboard.hardwareFlags())
        apply(areKeysUp ? session : chord.heldFlags)
    }

    /// Ends a hold whose release got lost. The system's word only counts once it has said that the key is down.
    private func checkKey(_ code: UInt16) {
        guard key != .up else { return }
        if keyboard.isKeyDown(code) { key = .seenDown } else if key == .seenDown { keyChanged(isDown: false) }
    }
}
