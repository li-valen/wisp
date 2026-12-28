import CoreGraphics
import WispHandsCore
@testable import WispHands

/// Somebody who uses a `FakeMac` with their own mouse and keyboard while a task runs: everything goes to the app in front.
extension FakeMac {
    struct Touches {
        var input, scroll, move, change: ContinuousClock.Instant?
        /// Of the keys and clicks in `input`, the last of each.
        var key, click: ContinuousClock.Instant?
        /// When Wisp has copied something for them.
        var copy: ContinuousClock.Instant?
        /// From then on their hands count as rested. What they did before that is not forgotten.
        var rest: ContinuousClock.Instant?
        /// When each app stopped being in front.
        var left: [String: ContinuousClock.Instant] = [:]
        /// When they last typed something in each.
        var typed: [String: ContinuousClock.Instant] = [:]
    }

    /// What the package knows of them.
    var person: Person {
        let since = { @Sendable [self] (which: @Sendable (Touches) -> ContinuousClock.Instant?) -> Duration in
            lock.withLock { which(touches) }?.duration(to: .now) ?? .seconds(1_000_000)
        }
        let quiet = { @Sendable (touches: Touches, all: [ContinuousClock.Instant?]) -> ContinuousClock.Instant? in
            all.compactMap { $0 }.max().flatMap { last in touches.rest.map { $0 >= last } == true ? nil : last }
        }
        return Person(
            quiet: { since { quiet($0, [$0.input, $0.scroll, $0.move, $0.change]) } }, mouseQuiet: { since { quiet($0, [$0.click, $0.scroll, $0.move]) } },
            sinceInput: { since { $0.input } }, sinceTyping: { since { $0.key } }, sinceScroll: { since { $0.scroll } },
            sinceSwitch: { since { $0.change } }, clipboard: { [self] in lock.withLock { copies } }, sinceCopied: { since { $0.copy } }
        )
    }

    func personTypes(_ text: String) {
        lock.withLock {
            (touches.input, touches.key) = (.now, .now)
            // An open menu takes them.
            for letter in text where !isHeld(letter) && menu == nil {
                if quirks.isSpotlightOpen { quirks.searched.append(letter) } else if let front {
                    insert(String(letter), in: front)
                    touches.typed[front] = .now
                }
            }
        }
    }

    private func isHeld(_ letter: Character) -> Bool {
        guard let holding, !isTypingProtectedForAll, let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else { return false }
        let units = Array(String(letter).utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        return holding(.keyDown, event)
    }

    func personMoves(to place: CGPoint) {
        lock.withLock {
            touches.move = .now
            pointer = place
        }
    }

    func personPresses(_ chord: KeyChord) {
        lock.withLock {
            (touches.input, touches.key) = (.now, .now)
            if chord.modifiers.contains(.command) || chord == KeyChord(.named(.enter)) { touches.change = .now }
            if let front { press(chord, in: front) }
        }
    }

    /// Also puts the focus there, if it is a field.
    func personClicks(_ node: MacNode) {
        lock.withLock {
            (touches.input, touches.click, touches.change) = (.now, .now, .now)
            let place = items[node.id]?.frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero
            let press = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: place, mouseButton: .left)
            if let holding, let press, holding(.leftMouseDown, press) { return }
            click(theirs: node.id)
        }
    }

    func click(theirs id: Int) {
        bringUp(root(of: id))
        if ["AXTextField", "AXTextArea"].contains(items[id]?.role) { setFocus(to: id) }
    }

    /// With cmd+tab as macOS does it: the app comes back with the window that it names by now.
    func personReturns(to app: String) {
        lock.withLock {
            (touches.input, touches.key, touches.change) = (.now, .now, .now)
            bringForward(app)
            if let window = apps[app]?.window { order = [window] + order.filter { $0 != window } }
        }
    }

    /// Other hands of Wisp's have done it for them.
    func didForThem(_ deed: Person.Deed) {
        lock.withLock {
            switch deed {
            case .scroll: touches.scroll = .now
            case .copy: touches.copy = .now
            case .click: (touches.input, touches.click, touches.change) = (.now, .now, .now)
            case .letters: (touches.input, touches.key) = (.now, .now)
            case .shortcut: (touches.input, touches.key, touches.change) = (.now, .now, .now)
            }
        }
    }

    func personScrolls() { lock.withLock { touches.scroll = .now } }

    /// With cmd+tab.
    func personGoes(to app: String) {
        lock.withLock {
            (touches.input, touches.key, touches.change) = (.now, .now, .now)
            if let window = apps[app]?.windows.last { bringUp(window) }
        }
    }

    /// They have touched nothing for a while since what they did last. So no test has to wait for that.
    func personRests() { lock.withLock { touches.rest = .now } }
}
