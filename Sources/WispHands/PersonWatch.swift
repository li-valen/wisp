import AppKit
import Carbon.HIToolbox
import WispHandsCore

/// Knows how long ago the person used the mouse and the keyboard, while Wisp uses them as well. Only times are kept, never what it was.
///
/// Two sources. The tap of `StopWatcher` sees the tag of each event, so it knows whose it is, but hears nothing before the first step, no key
/// while typing is protected, and never a move. The counters of macOS always work and do not say whose it was. They count for what the tap could not
/// hear, if it came clearly later than what Wisp has posted to the screen last. What Wisp sends to one app only reaches neither.
final class PersonWatch: @unchecked Sendable {  // everything mutable is guarded by `lock`
    enum Kind: CaseIterable, Sendable {
        /// `modifier` is Command, Shift and the like alone. That types nothing, and the talk shortcut is mostly made of them.
        case key, modifier, click, scroll, move
        /// A click on something of Wisp's own.
        case own
    }

    /// How much later than Wisp's own last event one has to be. Moves come in long rows, so of theirs only the first ones are missed.
    static let margin: Duration = .milliseconds(20), moveMargin: Duration = .milliseconds(100)
    /// How long a click may take from macOS to a window of Wisp's.
    static let delivery: Duration = .milliseconds(250)
    private static let never: Duration = .seconds(1_000_000)

    private let lock = NSLock()
    private var heard: [Kind: ContinuousClock.Instant] = [:]
    /// What Wisp has done for them with the mouse beside a task. No hand was on it.
    private var done: [Kind: ContinuousClock.Instant] = [:]
    private var switched: ContinuousClock.Instant?
    /// When the desktop has changed last.
    private var swiped: ContinuousClock.Instant?
    /// When Wisp has copied something for them beside a task.
    private var copied: ContinuousClock.Instant?
    /// A key that can only have typed something.
    private var typed: ContinuousClock.Instant?
    /// What was known right before the last click that was heard.
    private var beforeClick: (click: ContinuousClock.Instant?, switched: ContinuousClock.Instant?)
    private var posted: ContinuousClock.Instant?
    /// Whether the tap is on, which hears everything but moves, and until when it was.
    private var isListening = false, heardUntil: ContinuousClock.Instant?
    private let counted: @Sendable (Kind) -> Duration
    private let isProtected: @Sendable () -> Bool
    private let isHolding: @Sendable () -> Bool, isDragging: @Sendable () -> Bool
    private let now: @Sendable () -> ContinuousClock.Instant

    /// - Parameters:
    ///   - counted: How long ago macOS last saw something of the kind, whoever it came from.
    ///   - isProtected: Whether an app protects typing, so that no tap hears a key.
    ///   - isHolding: Whether Command, Option, Control or Shift is down.
    ///   - isDragging: Whether a mouse button is.
    init(
        counted: @escaping @Sendable (Kind) -> Duration, isProtected: @escaping @Sendable () -> Bool, isHolding: @escaping @Sendable () -> Bool,
        isDragging: @escaping @Sendable () -> Bool = { false }, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        (self.counted, self.isProtected, self.isHolding, self.isDragging, self.now) = (counted, isProtected, isHolding, isDragging, now)
    }

    /// `maySwitch`: whether it can have changed the app in front.
    func hears(_ kind: Kind, maySwitch: Bool = false) {
        let now = now()
        lock.withLock {
            if kind == .click { beforeClick = (heard[.click], switched) }
            heard[kind] = now
            if maySwitch { switched = now } else if kind == .key { typed = now }
        }
    }

    /// Wisp has just done that for them with other hands than those of the task. Its tag says that it was nobody.
    func didForThem(_ deed: Person.Deed) {
        switch deed {
        case .letters: hears(.key)
        case .shortcut: hears(.key, maySwitch: true)
        case .scroll: does { $0.done[.scroll] = $1 }
        case .click: does { ($0.done[.click], $0.switched) = ($1, $1) }
        case .copy: does { $0.copied = $1 }
        }
    }

    private func does(_ change: (PersonWatch, ContinuousClock.Instant) -> Void) {
        let now = now()
        lock.withLock { change(self, now) }
    }

    /// The tap is on from now on, or off.
    func listens(_ isOn: Bool) {
        // What was counted until now, nobody tells of any more.
        let (now, before) = (now(), Kind.allCases.map { ($0, sinceTheirs($0)) })
        lock.withLock {
            if isOn {
                for (kind, time) in before where time < Self.never { heard[kind] = now - time }
                // The counters do not say which key it was.
                if let key = heard[.key] { switched = max(switched ?? key, key) }
            }
            (isListening, heardUntil) = (isOn, isOn ? nil : now)
        }
    }

    /// Another desktop is there. Three fingers do that, and no key or click tells of it.
    func changesDesktop() {
        let now = now()
        lock.withLock { (switched, swiped) = (now, now) }
    }

    /// The click that has just come went to a window of Wisp's own. That uses no app, but their hands do not rest either.
    func clickWasForWisp() {
        let now = now()
        lock.withLock {
            heard[.own] = now
            if let click = heard[.click], click + Self.delivery > now { (heard[.click], switched) = beforeClick }
        }
    }

    /// Wisp posts something to the screen.
    func posts() {
        let now = now()
        lock.withLock { posted = now }
    }

    var person: Person {
        Person(
            quiet: { [self] in isHolding() || isDragging() ? .zero : (Kind.allCases.map(since) + [sinceSwipe()]).min() ?? Self.never },
            mouseQuiet: { [self] in isDragging() ? .zero : [Kind.click, .own, .scroll, .move].map(sinceTheirs).min() ?? Self.never },
            sinceInput: { [self] in min(since(.key), since(.click)) }, sinceTyping: { [self] in since(.key) }, sinceScroll: { [self] in since(.scroll) },
            sinceSwitch: { [self] in sinceSwitch() }, clipboard: { NSPasteboard.general.changeCount },
            sinceCopied: { [self] in
                let now = now()
                return lock.withLock { copied?.duration(to: now) } ?? Self.never
            }
        )
    }

    /// When they typed the last letter that the tap has heard. Nil if there was none.
    var lastTyped: ContinuousClock.Instant? { lock.withLock { typed } }

    /// Since a key or click that the tap has heard, so surely one of theirs, or that was done for them.
    func sinceHeard(_ kinds: [Kind] = [.key, .click]) -> Duration {
        let now = now()
        return lock.withLock { kinds.flatMap { [heard[$0], done[$0]] }.compactMap { $0?.duration(to: now) }.min() ?? Self.never }
    }

    private func since(_ kind: Kind) -> Duration {
        let now = now()
        return min(sinceTheirs(kind), lock.withLock { done[kind]?.duration(to: now) } ?? Self.never)
    }

    private func sinceTheirs(_ kind: Kind) -> Duration {
        let (now, counted) = (now(), counted(kind)), isHeard = kind != .move && !([.key, .modifier].contains(kind) && isProtected())
        return lock.withLock {
            let own = posted?.duration(to: now) ?? Self.never, heard = heard[kind]?.duration(to: now) ?? Self.never
            // Then the tap would have told, and an event of Wisp's own may be counted late when the Mac is busy.
            if isListening, isHeard { return heard }
            if kind == .click, let own = self.heard[.own], (.zero...Self.delivery).contains((now - counted).duration(to: own)) { return heard }
            return counted + (kind == .move ? Self.moveMargin : Self.margin) < own ? min(counted, heard) : heard
        }
    }

    private func sinceSwipe() -> Duration {
        let now = now()
        return lock.withLock { swiped?.duration(to: now) } ?? Self.never
    }

    /// While typing is protected no tap hears a key, and before and after a task there is none, so any that was counted may have been the one. If Wisp has
    /// typed since, nobody can tell while typing is protected.
    private func sinceSwitch() -> Duration {
        // cmd+tab ends when Command comes up.
        let now = now(), counted = min(counted(.key), counted(.modifier)), isProtected = isProtected()
        let key = lock.withLock {
            let known = switched?.duration(to: now) ?? Self.never, wasHeard = isListening || heardUntil.map { now - counted <= $0 } ?? false
            guard isProtected || !wasHeard else { return known }
            let own = posted?.duration(to: now) ?? Self.never
            return min(known, counted + Self.margin < own ? counted : isProtected ? .zero : known)
        }
        return min(key, since(.click))
    }
}

extension PersonWatch {
    /// The Mac's own counters. Asking them needs no permission. Never for all kinds of events at once, which some states never answer.
    static func live() -> PersonWatch {
        let watch = PersonWatch(
            counted: { kind in
                kind.types.map { .seconds(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)) }.min() ?? never
            }, isProtected: { IsSecureEventInputEnabled() }, isHolding: {
                let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
                return !CGEventSource.flagsState(.hidSystemState).isDisjoint(with: modifiers)
            }, isDragging: { [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.hidSystemState, button: $0) } }
        )
        // Always, because they may be gone before the first step. It says that the desktop is another one, and nothing else.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil
        ) { [weak watch] _ in watch?.changesDesktop() }
        return watch
    }
}

private extension PersonWatch.Kind {
    var types: [CGEventType] {
        switch self {
        case .key: return [.keyDown]
        case .modifier: return [.flagsChanged]
        case .click: return [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        case .scroll: return [.scrollWheel]
        case .own: return []
        case .move: return [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        }
    }
}
