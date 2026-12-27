import CoreGraphics
import Foundation

/// Posts events to the system, or records them in tests. Knows nothing about stopping: only `InputGate` calls it.
public protocol EventPosting: Sendable {
    func post(_ event: InputEvent) throws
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
    private let poster: any EventPosting
    /// Guards the two properties below, and is held while posting.
    private let lock = NSLock()
    private var held = HeldInput()
    private var reason: StopReason?

    public init(poster: any EventPosting) {
        self.poster = poster
    }

    /// Why it was stopped, or nil while it is open.
    public var stopReason: StopReason? {
        lock.withLock { reason }
    }

    /// Call it before anything that acts without posting events, such as opening an app or pressing through accessibility.
    public func check() throws {
        if let reason = stopReason { throw HandsStopped(reason: reason) }
    }

    public func post(_ event: InputEvent) throws {
        try lock.withLock {
            if let reason { throw HandsStopped(reason: reason) }
            // Noted first: if posting fails, letting go of something that is not held does no harm.
            held = held.after(event)
            try poster.post(event)
        }
    }

    /// Shuts the gate and lets go of everything. Safe from any thread and more than once; the first reason stays.
    /// Tries every release, then throws the first error. The gate is shut either way.
    public func stop(_ newReason: StopReason) throws {
        try lock.withLock {
            reason = reason ?? newReason
            let releases = held.releases
            held = HeldInput()
            let errors = releases.compactMap { event -> Error? in
                do { try poster.post(event) } catch { return error }
                return nil
            }
            if let first = errors.first { throw first }
        }
    }
}

/// The mouse button and keys that are down because of Wisp.
struct HeldInput: Equatable, Sendable {
    private struct Press: Equatable, Sendable {
        let button: MouseButton
        let origin: CGPoint
    }

    private let press: Press?
    private let keys: [KeyChord]

    init() {
        self.init(press: nil, keys: [])
    }

    private init(press: Press?, keys: [KeyChord]) {
        self.press = press
        self.keys = keys
    }

    func after(_ event: InputEvent) -> HeldInput {
        switch event {
        case let .buttonDown(button, at, _): return HeldInput(press: Press(button: button, origin: at), keys: keys)
        case .buttonUp: return HeldInput(press: nil, keys: keys)
        case let .keyDown(chord): return HeldInput(press: press, keys: keys.filter { $0 != chord } + [chord])
        case let .keyUp(chord): return HeldInput(press: press, keys: keys.filter { $0 != chord })
        case .move, .drag, .text, .scroll: return self
        }
    }

    /// A drag goes back to where it began before the button is let go, because letting go is what drops things.
    var releases: [InputEvent] {
        let button = press.map { [InputEvent.drag($0.button, to: $0.origin), .buttonUp($0.button, at: $0.origin)] } ?? []
        return button + keys.reversed().map { .keyUp($0) }
    }
}
