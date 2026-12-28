import CoreGraphics
import Foundation
import WispHandsCore

/// Borrows the front, the pointer and the keyboard of the person for one step, and gives all of it back, however the step went.
struct FrontLoan<Desktop: AccessDesktop>: Sendable {
    /// Carries out the step as if the window had been in front all the time. Its pauses have to be these.
    typealias Work = @Sendable (@escaping InputRunner.Sleep) async throws -> Void

    /// How far the pointer may be from where Wisp has put it and still count as untouched.
    private static var hair: Double { 3 }
    /// How long macOS may take to put the pointer where an event says.
    private static var pointerTime: Duration { .milliseconds(100) }
    private static var betweenLooks: Duration { .milliseconds(2) }

    let probe: ScreenProbe<Desktop>
    let fronts: FrontSwitch
    let mac: LoanMac

    // MARK: - The window is in front already

    /// Only the pointer is borrowed. Their keys are not held back, because a long text takes longer than that may last. So whoever uses the window
    /// meanwhile stops the step at its next pause.
    /// - Parameter returnsPointer: Not after a drag or a scroll. macOS and the app may still go by where the pointer is, and nobody says when they
    ///   are done: what was dragged would be dropped somewhere else.
    func inPlace(_ gate: InputGate, returnsPointer: Bool, _ work: Work) async throws {
        let (pointer, posted, begin) = (returnsPointer ? mac.pointer() : nil, gate.toScreen.count, ContinuousClock.now)
        let sleep: InputRunner.Sleep = { [probe, mac] time in
            try await probe.sleep(time)
            if mac.sinceInput() < begin.duration(to: .now) { throw HandsFailure.interrupted }
        }
        do { try await work(sleep) } catch {
            await Once { await giveBack(pointer, gate, since: posted) }.isDone()
            throw Self.hasDoneNothing(error, gate, since: posted) ? NeedsHands() : error
        }
        await giveBack(pointer, gate, since: posted)
    }

    // MARK: - Something else is in front

    /// Throws `NeedsHands` as long as nothing has arrived anywhere. Returns once everything is back.
    func run(_ gate: InputGate, _ work: Work) async throws {
        try gate.check()
        guard mac.quiet() >= HandsTiming.rest, !mac.keys.isProtected(), !mac.isMenuOpen() else { throw NeedsHands() }
        let before = try await probe.answer(probe.desktop.arrangement)
        let (pointer, posted) = (mac.pointer(), gate.toScreen.count)
        let back = Once { await giveBack(before, pointer, gate, since: posted) }
        guard let theirs = before.app else { throw NeedsHands() }  // nobody knows who would get their keys
        // Should the time run out while an app hangs, they need not wait for it.
        guard let hold = KeyHold.begin(for: theirs, mac.keys, onLimit: { back.begin() }) else { throw HandsFailure.onlyInFront }
        gate.lend { !hold.isOver }
        let result = await outcome(of: work, holding: hold)
        // In a task of its own: whoever has stopped or cancelled the step gets their front back all the same.
        await back.isDone()
        hold.finish()
        gate.lend(while: nil)
        guard case let .failure(error) = result else { return }
        throw Self.hasDoneNothing(error, gate, since: posted) ? NeedsHands() : error
    }

    private func outcome(of work: Work, holding hold: KeyHold) async -> Result<Void, any Error> {
        let sleep: InputRunner.Sleep = { [probe] time in
            try await probe.sleep(time)
            if hold.hasCaught || hold.isOver { throw HandsFailure.interrupted }
        }
        do {
            try probe.desktop.comeForward()
            let isThere = try await probe.with(sleep).waits(HandsTiming.front) { try await probe.answer(probe.desktop.sight) == .inFront }
            guard isThere else { return .failure(HandsFailure.covered) }
            return .success(try await work(sleep))
        } catch { return .failure(error) }
    }

    /// Only what breaks off because of the person can be done later instead. Any other failure stays what it is.
    private static func hasDoneNothing(_ error: any Error, _ gate: InputGate, since posted: Int) -> Bool {
        error as? HandsFailure == .interrupted && gate.toScreen.count == posted
    }

    // MARK: - Giving back

    private func giveBack(_ before: Arrangement, _ pointer: CGPoint?, _ gate: InputGate, since posted: Int) async {
        await untilTakenIn(gate, since: posted)
        await giveBack(pointer, gate, since: posted)
        // Not if another app has come up: that is for whoever follows the step.
        if let app = before.app, let own = ownApp(), fronts.front() == own { await fronts.give(to: app) }
        before.putBack()
    }

    /// The app has to have got the last event, or a shortcut would find it no longer active and do nothing.
    private func untilTakenIn(_ gate: InputGate, since posted: Int) async {
        let screen = gate.toScreen
        guard screen.count > posted, let last = screen.last else { return }
        do { try await probe.sleep(HandsTiming.afterLoan - last.duration(to: .now)) } catch {
            // Only a test's sleep ends early.
        }
        do { _ = try probe.desktop.sight() } catch {
            // It answers once it has worked off what came before, or it hangs, and then nothing helps.
        }
    }

    /// If Wisp has moved it, and nobody since.
    private func giveBack(_ pointer: CGPoint?, _ gate: InputGate, since posted: Int) async {
        let screen = gate.toScreen
        guard let pointer, screen.count > posted, let placed = screen.pointer, placed != pointer, await isAt(placed) else { return }
        mac.movePointer(pointer)
    }

    /// Whether the pointer is where Wisp has put it last. An event may take a moment.
    func isAt(_ place: CGPoint) async -> Bool {
        let isThere = { mac.pointer().map { hypot($0.x - place.x, $0.y - place.y) <= Self.hair } ?? true }
        for _ in 0..<Int(Self.pointerTime / Self.betweenLooks) {
            if isThere() { return true }
            do { try await InputRunner.exactSleep(Self.betweenLooks) } catch { return isThere() }
        }
        return isThere()
    }

    private func ownApp() -> Int32? {
        do { return try probe.desktop.eventTarget()?.pid } catch { return nil }
    }
}

/// What a loan needs of macOS. Closures, so that no test borrows anything.
struct LoanMac: Sendable {
    /// How long the person has touched nothing at all, and how long ago they pressed or clicked something.
    let quiet: @Sendable () -> Duration
    let sinceInput: @Sendable () -> Duration
    /// Whether a menu is open. It would close, and the person may be about to choose from it.
    let isMenuOpen: @Sendable () -> Bool
    /// Nil when nobody can say.
    let pointer: @Sendable () -> CGPoint?
    let movePointer: @Sendable (CGPoint) -> Void
    let keys: KeyHold.Mac

    /// Lends nothing.
    static let none = LoanMac(
        quiet: { .seconds(60) }, sinceInput: { .seconds(60) }, isMenuOpen: { false }, pointer: { nil }, movePointer: { _ in }, keys: .none
    )

    static func live(_ person: PersonWatch) -> LoanMac {
        LoanMac(
            quiet: person.person.quiet, sinceInput: { person.sinceHeard() }, isMenuOpen: { WindowOrder.isMenuOpen(in: WindowOrder.windows(), without: getpid()) },
            pointer: { CGEvent(source: nil)?.location }, movePointer: { place in
                // It tells no app, and macOS would leave the mouse without effect for a moment after it.
                CGWarpMouseCursorPosition(place)
                CGAssociateMouseAndMouseCursorPosition(1)
                person.posts()
            }, keys: .live
        )
    }
}

/// Work that is done once, whoever asks first. Nobody can cancel it.
private final class Once: @unchecked Sendable {  // `task` is guarded by `lock`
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
