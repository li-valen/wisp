import ApplicationServices
import Carbon.HIToolbox
import WispHandsCore

/// Holds back what the person types while Wisp has borrowed their front, and hands it on to their own app.
///
/// It ends by itself once `limit` is over, whatever becomes of the code that has begun it: the alarm is set before there is a tap, it needs
/// neither the main thread nor a task of Swift's, and it keeps the hold alive until then. A key that comes later than that is not held even if
/// the alarm is late. If Wisp itself crashes, macOS takes its tap away.
final class KeyHold: @unchecked Sendable {  // everything mutable is guarded by `lock`
    static let limit: Duration = .milliseconds(1500)

    /// Gets each key and click of the person's before any app does. True for those that no app may get now.
    typealias Keeps = @Sendable (CGEventType, CGEvent) -> Bool

    /// Closures, so that no test holds back anything.
    struct Mac: Sendable {
        /// Begins to ask about every event. Returns how to end that, or nil if macOS does not allow it.
        let tap: @Sendable (@escaping Keeps) -> (@Sendable () -> Void)?
        /// Whether an app protects typing. Then no tap hears a key, and the person may be in the middle of a password.
        let isProtected: @Sendable () -> Bool
        let deliver: @Sendable (CGEvent, pid_t) -> Void
        /// A click that was held back happens now, where it was made. Returns once the app in front has it, or the next letter could come first.
        let click: @Sendable (CGEvent) -> Void
        let now: @Sendable () -> ContinuousClock.Instant
        let after: @Sendable (Duration, @escaping @Sendable () -> Void) -> Void
    }

    private let app: pid_t?
    private let mac: Mac
    private let end: ContinuousClock.Instant
    private let onLimit: @Sendable () -> Void
    private let lock = NSLock()
    private var close: (@Sendable () -> Void)?
    /// Whether the pointer was all the time where they have put it. Otherwise their click was meant for something else than what it would hit.
    private let isPointerTheirs: @Sendable () -> Bool
    private var events: [CGEvent] = []
    /// What has gone down since it began, by key code, and mouse buttons below zero. What was down before comes up where it went down.
    private var down: Set<Int64> = []
    private var caught = false
    private var over = false

    private init(for app: pid_t?, _ mac: Mac, isPointerTheirs: @escaping @Sendable () -> Bool, onLimit: @escaping @Sendable () -> Void) {
        (self.app, self.mac, self.isPointerTheirs, self.onLimit) = (app, mac, isPointerTheirs, onLimit)
        end = mac.now() + Self.limit
    }

    /// Nil while typing is protected, and when macOS allows no tap.
    /// - Parameters:
    ///   - app: Theirs, which gets the keys afterwards.
    ///   - isPointerTheirs: Asked at the end. False once Wisp has moved the pointer.
    ///   - onLimit: Called if it had to end by itself, when nothing is held any more and before the keys go out: they may be for another window
    ///     of the very app that was borrowed. Has to return soon.
    static func begin(
        for app: pid_t?, _ mac: Mac, isPointerTheirs: @escaping @Sendable () -> Bool = { true }, onLimit: @escaping @Sendable () -> Void = {}
    ) -> KeyHold? {
        guard !mac.isProtected() else { return nil }
        let hold = KeyHold(for: app, mac, isPointerTheirs: isPointerTheirs, onLimit: onLimit)
        mac.after(limit) { hold.finish(isLimit: true) }
        guard let close = mac.tap({ hold.keeps($0, $1) }) else {
            hold.finish(isLimit: false)
            return nil
        }
        let isLate = hold.lock.withLock {
            if !hold.over { hold.close = close }
            return hold.over
        }
        if isLate { close() }
        return hold
    }

    /// Whether they have pressed or clicked anything since it began.
    var hasCaught: Bool { lock.withLock { caught } }
    var isOver: Bool { lock.withLock { over } }
    /// Until the limit.
    var left: Duration { isOver ? .zero : mac.now().duration(to: end) }

    /// Everything goes out in order. A click only if the pointer was where they thought.
    func finish() { finish(isLimit: false) }

    private func finish(isLimit: Bool) {
        let left: (events: [CGEvent], close: (@Sendable () -> Void)?)? = lock.withLock {
            guard !over else { return nil }
            over = true
            defer { (events, close) = ([], nil) }
            return (events, close)
        }
        guard let left else { return }
        left.close?()
        if isLimit { onLimit() }
        guard let app else { return }
        let mayClick = isPointerTheirs()
        for event in left.events {
            if Self.isKey(event.type) { mac.deliver(event, app) } else if mayClick { mac.click(event) }
        }
    }

    private func keeps(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // Without the tap the next key would go to the app of the task.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput || mac.now() >= end {
            finish(isLimit: true)
            return false
        }
        guard event.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value else { return false }
        let isKey = Self.isKey(type)
        let number = isKey ? event.getIntegerValueField(.keyboardEventKeycode) : -1 - event.getIntegerValueField(.mouseEventButtonNumber)
        return lock.withLock {
            guard !over else { return false }
            if [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) { down.insert(number) }
            guard down.contains(number) else { return false }
            caught = true
            if let copy = event.copy() { events.append(copy) }
            return true
        }
    }

    private static func isKey(_ type: CGEventType) -> Bool { type == .keyDown || type == .keyUp }
}
