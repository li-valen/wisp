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
    /// What has to be left of a hold to wait for something that may never come.
    private static var reserve: Duration { .milliseconds(300) }

    let probe: ScreenProbe<Desktop>
    let fronts: FrontSwitch
    let mac: LoanMac
    /// Sends an app back that comes forward unasked.
    let late: LateFront
    let keeper: FrontGuard

    init(probe: ScreenProbe<Desktop>, fronts: FrontSwitch, mac: LoanMac) {
        (self.probe, self.fronts, self.mac) = (probe, fronts, mac)
        late = LateFront(fronts, sinceSwitch: mac.sinceSwitch, sinceTyping: mac.sinceTyping)
        keeper = FrontGuard(fronts, mac) { [desktop = probe.desktop] app in mac.pointer().map { desktop.windowOwners()?.owner($0) == app } ?? false }
    }

    // MARK: - The window is in front already

    /// Only the pointer is borrowed. Their keys are not held back, because a long text takes longer than that may last. So whoever uses the window
    /// meanwhile stops the step at its next pause.
    /// - Parameters:
    ///   - returnsPointer: Not after a drag. macOS and the app may still go by where the pointer is, and nobody says when they are done: what was dragged would
    ///     be dropped somewhere else.
    ///   - isBesideThem: Whether they write in another window. Then only a click stops the step.
    func inPlace(_ gate: InputGate, returnsPointer: Bool, isBesideThem: Bool = false, _ work: Work) async throws {
        let (pointer, before, begin) = (returnsPointer ? mac.pointer() : nil, gate.toScreen, ContinuousClock.now)
        late.isOver()  // what comes up from here on may be what this step is for
        let sleep: InputRunner.Sleep = { [probe, mac] time in
            try await probe.sleep(time)
            if (isBesideThem ? mac.sinceClick() : mac.sinceInput()) < begin.duration(to: .now) { throw HandsFailure.interrupted }
        }
        do { try await work(sleep) } catch {
            await Once { await giveBack(pointer, gate, since: before.count) }.isDone()
            throw Self.hasDoneNothing(error, gate, since: before) ? NeedsHands() : error
        }
        if gate.toScreen.lastWasScroll { await untilTakenIn(gate, since: before.count) }
        await giveBack(pointer, gate, since: before.count)
    }

    // MARK: - Something else is in front

    /// Throws `NeedsHands` as long as nothing has arrived anywhere. Returns once everything is back.
    /// - Returns: The window that the step has brought up, if the person uses the app of the task themselves. That names theirs again by then.
    func run(_ gate: InputGate, _ work: Work) async throws -> Int? {
        try await keeper.borrows { try await lent(gate, work) }
    }

    private func lent(_ gate: InputGate, _ work: Work) async throws -> Int? {
        try gate.check()
        await late.decides()
        guard mac.canLend else { throw NeedsHands() }
        let before = try await probe.answer(probe.desktop.arrangement)
        let (pointer, posted, own, begin) = (mac.pointer(), gate.toScreen, ownApp(), ContinuousClock.now)
        let back = Once {
            await giveBack(before, pointer, gate, since: posted.count)
            watch(before, since: begin)
        }
        guard let theirs = before.app else { throw NeedsHands() }  // nobody knows who would get their keys
        if let own {
            late.isOver(own)
            // In their own app that window has its keys back with everything else.
            if own != theirs, keeper.notes(own, giving: try await probe.answer(probe.desktop.eventTarget)?.window) { probe.desktop.forgetTyping() }
        }
        do {
            return try await mac.holdingKeys(of: theirs, gate, back, first: { returnKeys(before, own) }) { hold in
                try await carryOut(work, holding: hold)
                guard before.window != nil else { return nil }
                await untilTakenIn(gate, since: posted.count)
                return await broughtUp(besides: before, hold)
            }
        } catch is LoanMac.NothingHeld {
            throw HandsFailure.onlyInFront
        } catch is LoanMac.TimeIsUp {
            try gate.check()  // after a stop that is the reason
            throw HandsFailure.interrupted
        } catch is KeysAreFree {
            throw Self.hasDoneNothing(gate, since: posted) ? HandsFailure.onlyInFront : .interrupted
        } catch {
            throw Self.hasDoneNothing(error, gate, since: posted) ? NeedsHands() : error
        }
    }

    /// The window in front protects typing, as some terminals do once they are there. Then no tap gets a key, and none is held back.
    private struct KeysAreFree: Error {}

    private func carryOut(_ work: Work, holding hold: KeyHold) async throws {
        let sleep: InputRunner.Sleep = { [probe] time in
            try await probe.sleep(time)
            try check(hold)
        }
        do { try probe.desktop.comeForward() } catch AccessError.busy {
            // It has got the request, and does it once it can.
        }
        let isThere = try await probe.with(sleep).waits(HandsTiming.front) { try await probe.answer(probe.desktop.sight) == .inFront }
        guard isThere else { throw HandsFailure.covered }
        try check(hold)
        try await work(sleep)
    }

    private func check(_ hold: KeyHold) throws {
        if hold.hasCaught || hold.isOver { throw HandsFailure.interrupted }
        if mac.keys.isProtected() { throw KeysAreFree() }
    }

    /// It may take a moment, and once their window has the keys again, nobody could tell it from one of theirs.
    private func broughtUp(besides before: Arrangement, _ hold: KeyHold) async -> Int? {
        let end = ContinuousClock.now + HandsTiming.newWindow
        do {
            let own = try probe.desktop.frontApp()?.windowNumber
            while true {
                if let window = try probe.desktop.namedWindow(), ![own, before.window].contains(window) { return window }
                guard ContinuousClock.now < end, hold.left > Self.reserve, !hold.hasCaught else { return nil }
                try await InputRunner.exactSleep(.milliseconds(10))
            }
        } catch { return nil }  // it is busy, or the task was stopped, and the step is done all the same
    }

    /// Only what breaks off because of the person can be done later instead. Any other failure stays what it is.
    private static func hasDoneNothing(_ error: any Error, _ gate: InputGate, since before: InputGate.Posted) -> Bool {
        error as? HandsFailure == .interrupted && hasDoneNothing(gate, since: before)
    }

    private static func hasDoneNothing(_ gate: InputGate, since before: InputGate.Posted) -> Bool {
        let now = gate.toScreen
        return now.count == before.count && now.presses == before.presses
    }

    // MARK: - Giving back

    private func giveBack(_ before: Arrangement, _ pointer: CGPoint?, _ gate: InputGate, since posted: Int) async {
        await untilTakenIn(gate, since: posted)
        await giveBack(pointer, gate, since: posted)
        // Not if another app has come up: that is for whoever follows the step.
        if let app = before.app, let own = ownApp(), fronts.front() == own { await fronts.give(to: app) }
        before.putBack()
    }

    /// An app that was only busy still brings its window up once it has worked off what came before, also for a request that is not needed any more.
    private func watch(_ before: Arrangement, since begin: ContinuousClock.Instant) {
        guard let theirs = before.app, let own = ownApp(), theirs != own else { return }
        late.watch(own, for: HandsTiming.late, since: begin, theirs: theirs, after: before.putBack)
    }

    /// The time has run out, and the keys that were held go out next: with one short call, because the app of the task may hang.
    private func returnKeys(_ before: Arrangement, _ own: Int32?) {
        guard before.window == nil, let app = before.app, app != own else { return before.returnKeys() }
        do { try fronts.push(app) } catch {
            // Whoever gives everything back tries again.
        }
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
