import WispHandsCore
@testable import WispHands

/// Somebody who uses a `FakeMac` with their own mouse and keyboard while a task runs: everything goes to the app in front.
extension FakeMac {
    struct Touches {
        var input, scroll, change: ContinuousClock.Instant?
        /// When each app stopped being in front.
        var left: [String: ContinuousClock.Instant] = [:]
    }

    /// What the package knows of them.
    var person: Person {
        let since = { @Sendable [self] (which: @Sendable (Touches) -> ContinuousClock.Instant?) -> Duration in
            lock.withLock { which(touches) }?.duration(to: .now) ?? .seconds(1_000_000)
        }
        return Person(
            quiet: { min(since { $0.input }, since { $0.scroll }) }, sinceInput: { since { $0.input } }, sinceScroll: { since { $0.scroll } },
            sinceSwitch: { since { $0.change } }, clipboard: { 0 }
        )
    }

    func personTypes(_ text: String) {
        lock.withLock {
            touches.input = .now
            if let front { insert(text, in: front) }
        }
    }

    func personPresses(_ chord: KeyChord) {
        lock.withLock {
            touches.input = .now
            if chord.modifiers.contains(.command) || chord == KeyChord(.named(.enter)) { touches.change = .now }
            if let front { press(chord, in: front) }
        }
    }

    /// Also puts the focus there, if it is a field.
    func personClicks(_ node: MacNode) {
        lock.withLock {
            (touches.input, touches.change) = (.now, .now)
            bringUp(root(of: node.id))
            if ["AXTextField", "AXTextArea"].contains(items[node.id]?.role) { setFocus(to: node.id) }
        }
    }

    func personScrolls() { lock.withLock { touches.scroll = .now } }

    /// With cmd+tab.
    func personGoes(to app: String) {
        lock.withLock {
            (touches.input, touches.change) = (.now, .now)
            if let window = apps[app]?.windows.last { bringUp(window) }
        }
    }

    /// They have touched nothing for a long time.
    func personRests() { lock.withLock { (touches.input, touches.scroll, touches.change) = (nil, nil, nil) } }
}
