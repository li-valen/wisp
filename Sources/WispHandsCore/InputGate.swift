import CoreGraphics
import Foundation

/// Posts events to the system, or records them in tests. Knows nothing about stopping: only `InputGate` calls it.
public protocol EventPosting: Sendable {
    /// To the screen.
    func post(_ event: InputEvent) throws
    func post(_ event: InputEvent, to target: EventTarget) throws
}

extension EventPosting {
    /// For stand-ins that only note what is posted.
    public func post(_ event: InputEvent, to target: EventTarget) throws { try post(event) }
}

/// Thrown by whatever tries to act after a stop.
public struct HandsStopped: Error, Equatable, Sendable {
    public let reason: StopReason

    public init(reason: StopReason) {
        self.reason = reason
    }
}

/// The only way to the poster. Once `stop` returns, no thread can post anything more, and nothing is held down.
///
/// Make a new gate for every task. A gate that was stopped stays shut, so work left over from a stopped task cannot act in
/// the next one.
public final class InputGate: @unchecked Sendable {
    /// What was done so far that the person could see, and that must not be done twice.
    public struct Posted: Sendable {
        public fileprivate(set) var count = 0
        public fileprivate(set) var last: ContinuousClock.Instant?
        /// Where the last click, drag or move has put the person's pointer. Nil if none has.
        public fileprivate(set) var pointer: CGPoint?
        /// How often that was.
        public fileprivate(set) var moves = 0
        /// The wheel turns what is under the pointer, so that has to stay a moment longer.
        public fileprivate(set) var lastWasScroll = false
        /// How often something was pressed through accessibility.
        public fileprivate(set) var presses = 0
    }

    private let poster: any EventPosting
    private let rest: HandsRest
    /// Guards everything below, and is held while posting.
    private let lock = NSLock()
    private var held = HeldInput()
    private var reason: StopReason?
    private var posted = Posted()
    private var isLent: (@Sendable () -> Bool)?

    public init(poster: any EventPosting, rest: HandsRest = HandsRest()) {
        (self.poster, self.rest) = (poster, rest)
    }

    /// Why it was stopped, or nil while it is open.
    public var stopReason: StopReason? {
        lock.withLock { reason }
    }

    public var toScreen: Posted { lock.withLock { posted } }

    /// The front is borrowed for as long as this says yes. After that nothing more goes to the screen, because it would land in the person's own
    /// app, and nothing is pressed, because an app that is not active answers "ok" and may do nothing. Until this is called with nil. What is held
    /// down can still be let go of.
    public func lend(while isLent: (@Sendable () -> Bool)?) { lock.withLock { self.isLent = isLent } }

    /// Call it before anything that acts without posting events, such as opening an app or pressing through accessibility. Never holds the lock
    /// while that acts: an app may take long to answer, and `stop` has to return at once.
    public func check() throws {
        let (reason, isLent) = lock.withLock { (reason, isLent) }
        if let reason { throw HandsStopped(reason: reason) }
        if isLent?() == false { throw HandsFailure.interrupted }
    }

    /// Call it before the next letters of a text: the person may have begun to talk to Wisp, and what they have said may end it. Not in a loan, which cannot last.
    public func waitsForRest() async throws {
        guard lock.withLock({ isLent == nil }) else { return }
        do { try await rest.waits { try check() } } catch is TheySpoke { throw HandsFailure.theySpoke }
    }

    /// Call it around whatever opens something and holds their keys for that. Nil if the hands rest, and then nothing of it was done.
    public func holdsKeys<Value>(_ step: () async throws -> Value) async rethrows -> Value? { try await rest.unlessOn(whileItHoldsKeys: step) }

    /// Something was pressed through accessibility.
    public func notesPress() { lock.withLock { posted.presses += 1 } }

    public func post(_ event: InputEvent, to target: EventTarget = .screen) throws {
        try lock.withLock {
            if let reason { throw HandsStopped(reason: reason) }
            if target == .screen, isLent?() == false { throw HandsFailure.interrupted }
            // Noted first: if posting fails, letting go of something that is not held does no harm.
            held = held.after(event, to: target)
            if target == .screen { note(event) }
            try poster.post(event, to: target)
        }
    }

    /// Lets go of a key, also if nothing may be pressed any more by now. After a stop that has been done.
    public func lifts(_ chord: KeyChord, to target: EventTarget = .screen) throws { try letGo(of: HeldInput().after(.keyDown(chord), to: target)) }

    /// Lets go of what a plan holds that broke off, also when the front is not borrowed any more. After a stop that has been done.
    func letGo(of held: HeldInput) throws {
        try lock.withLock {
            for (event, target) in held.releases where reason == nil {
                self.held = self.held.after(event, to: target)
                if target == .screen { note(event) }
                try poster.post(event, to: target)
            }
        }
    }

    /// Holding the lock.
    private func note(_ event: InputEvent) {
        posted.count += 1
        posted.last = .now
        posted.lastWasScroll = if case .scroll = event { true } else { false }
        guard let place = event.place else { return }
        (posted.pointer, posted.moves) = (place, posted.moves + 1)
    }

    /// Shuts the gate and lets go of everything. Safe from any thread and more than once; the first reason stays.
    /// Tries every release, then throws the first error. The gate is shut either way.
    public func stop(_ newReason: StopReason) throws {
        try lock.withLock {
            reason = reason ?? newReason
            let releases = held.releases
            held = HeldInput()
            for (event, target) in releases where target == .screen { note(event) }
            let errors = releases.compactMap { event, target -> Error? in
                do { try poster.post(event, to: target) } catch { return error }
                return nil
            }
            if let first = errors.first { throw first }
        }
    }
}

/// The mouse button and keys that are down because of Wisp, and where: each has to come up where it went down.
struct HeldInput: Equatable, Sendable {
    private struct Press: Equatable, Sendable {
        let button: MouseButton
        let origin: CGPoint
        let target: EventTarget
    }

    private struct Key: Equatable, Sendable {
        let chord: KeyChord
        let target: EventTarget
    }

    private let press: Press?
    private let keys: [Key]

    init() {
        self.init(press: nil, keys: [])
    }

    private init(press: Press?, keys: [Key]) {
        self.press = press
        self.keys = keys
    }

    func after(_ event: InputEvent, to target: EventTarget) -> HeldInput {
        switch event {
        case let .buttonDown(button, at, _): return HeldInput(press: Press(button: button, origin: at, target: target), keys: keys)
        case .buttonUp: return HeldInput(press: nil, keys: keys)
        case let .keyDown(chord):
            let key = Key(chord: chord, target: target)
            return HeldInput(press: press, keys: keys.filter { $0 != key } + [key])
        case let .keyUp(chord): return HeldInput(press: press, keys: keys.filter { $0 != Key(chord: chord, target: target) })
        case .move, .drag, .text, .scroll: return self
        }
    }

    /// A drag goes back to where it began before the button is let go, because letting go is what drops things.
    var releases: [(InputEvent, EventTarget)] {
        let button = press.map {
            [(InputEvent.drag($0.button, to: $0.origin), $0.target), (.buttonUp($0.button, at: $0.origin), $0.target)]
        } ?? []
        return button + keys.reversed().map { (.keyUp($0.chord), $0.target) }
    }
}
