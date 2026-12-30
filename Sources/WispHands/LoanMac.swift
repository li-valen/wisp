import AppKit
import WispHandsCore

/// What a loan needs of macOS. Closures, so that no test borrows anything.
struct LoanMac: Sendable {
    /// How long the person has touched nothing at all, and how long ago they pressed or clicked something, or something that can change apps.
    let quiet: @Sendable () -> Duration
    let sinceInput: @Sendable () -> Duration
    let sinceSwitch: @Sendable () -> Duration
    /// Since they pressed, clicked or scrolled something.
    let sinceUse: @Sendable () -> Duration
    /// Since they pressed a key, and since they clicked.
    let sinceTyping: @Sendable () -> Duration, sinceClick: @Sendable () -> Duration
    /// Whether a menu is open. It would close, and the person may be about to choose from it.
    let isMenuOpen: @Sendable () -> Bool
    /// Whether somebody else has the keyboard than the app in front, as Spotlight does. It would close, and what they look for would stand in their text.
    let isKeyboardElsewhere: @Sendable () -> Bool
    /// Nil when nobody can say.
    let pointer: @Sendable () -> CGPoint?
    let movePointer: @Sendable (CGPoint) -> Void
    let keys: KeyHold.Mac
    /// How often something was put on the clipboard.
    var copies: @Sendable () -> Int = { 0 }

    /// Whether the person would hardly notice it now.
    var canLend: Bool { quiet() >= HandsTiming.rest && !keys.isProtected() && !isMenuOpen() && !isKeyboardElsewhere() }

    /// Whether they are in the middle of a text: a letter within the last seconds, and nothing since that can change apps. Whoever has just pressed Return in
    /// Spotlight waits for an app.
    static func isWriting(sinceTyping: Duration, sinceSwitch: Duration) -> Bool {
        sinceTyping < HandsTiming.typing && sinceTyping + PersonWatch.margin < sinceSwitch
    }

    /// Lends nothing.
    static let none = LoanMac(
        quiet: { .seconds(60) }, sinceInput: { .seconds(60) }, sinceSwitch: { .seconds(60) }, sinceUse: { .seconds(60) }, sinceTyping: { .seconds(60) },
        sinceClick: { .seconds(60) }, isMenuOpen: { false }, isKeyboardElsewhere: { false },
        pointer: { nil }, movePointer: { _ in }, keys: .none
    )

    static func live(_ person: PersonWatch) -> LoanMac {
        LoanMac(
            quiet: person.person.quiet, sinceInput: { person.sinceHeard() }, sinceSwitch: person.person.sinceSwitch, sinceUse: person.person.sinceUse,
            sinceTyping: person.person.sinceTyping, sinceClick: { person.sinceHeard([.click]) },
            isMenuOpen: { WindowOrder.isMenuOpen(in: WindowOrder.windows(), without: getpid()) }, isKeyboardElsewhere: {
                // Nil: nobody can say, and then it is taken to be with the app in front.
                guard let app = MacDesktop.keyboardProcess(), let front = NSWorkspace.shared.frontmostApplication else { return false }
                return app != front.processIdentifier
            }, pointer: { CGEvent(source: nil)?.location }, movePointer: { place in
                // It tells no app, and macOS would leave the mouse without effect for a moment after it.
                CGWarpMouseCursorPosition(place)
                CGAssociateMouseAndMouseCursorPosition(1)
                person.posts()
            }, keys: .live, copies: person.person.clipboard
        )
    }

    // MARK: - Holding their keys meanwhile

    /// macOS lets nobody hold them, so nothing was begun.
    struct NothingHeld: Error {}
    /// The time was over before the work was. Doing it again would take as long.
    struct TimeIsUp: Error {}

    /// Does the work while what the person types is held back, and lets go once `back` has put everything where it was. That happens however the
    /// work went, and also after a stop. Should the time run out while an app hangs, `back` begins at once, and they need not wait for it.
    /// - Parameters:
    ///   - app: Theirs, which gets the keys.
    ///   - first: Gives their app or window the keys back if the time has run out, before those that were held go out. It has to be short.
    func holdingKeys<Value>(
        of app: pid_t, _ gate: InputGate, _ back: Once, first: @escaping @Sendable () -> Void, _ work: (KeyHold) async throws -> Value
    ) async throws -> Value {
        let moves = gate.toScreen.moves
        let onLimit: @Sendable () -> Void = {
            first()
            back.begin()
        }
        guard let hold = KeyHold.begin(for: app, keys, isPointerTheirs: { gate.toScreen.moves == moves }, onLimit: onLimit) else { throw NothingHeld() }
        gate.lend { !hold.isOver }
        let result: Result<Value, any Error>
        do { result = .success(try await work(hold)) } catch { result = .failure(error) }
        let isTooLate = hold.isOver
        // In a task of its own: whoever has stopped or cancelled the step gets everything back all the same.
        await back.isDone()
        hold.finish()
        gate.lend(while: nil)
        // Somebody else was in front for the last part of it, where a press may have done nothing.
        if isTooLate { throw TimeIsUp() }
        return try result.get()
    }
}

/// Work that is done once, whoever asks first. Nobody can cancel it.
final class Once: @unchecked Sendable {  // `task` is guarded by `lock`
    private let lock = NSLock()
    private let work: @Sendable () async -> Void
    private var task: Task<Void, Never>?

    init(_ work: @escaping @Sendable () async -> Void) { self.work = work }

    @discardableResult
    func begin() -> Task<Void, Never> {
        lock.withLock {
            let task = task ?? Task { [work] in await work() }
            self.task = task
            return task
        }
    }

    func isDone() async { await begin().value }
}
