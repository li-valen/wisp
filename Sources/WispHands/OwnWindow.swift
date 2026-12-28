import ApplicationServices
import Foundation
import os
import WispHandsCore

/// Opens a page or folder in the app that the person is using right now, in a new window that ends up behind theirs. macOS alone would add a tab to
/// the window that they are writing in, over their text.
///
/// Their keys are held back meanwhile, as in a loan, but do not break it off: they come after it, in their own window. The next page of the same task
/// goes to the same window.
struct OwnWindow: Sendable {
    /// Opens a new window in Safari, in browsers on Chromium, in Firefox and in the Finder.
    static let newWindow = KeyChord(.character("n"), .command)
    /// How much of a hold has to be left when the page is sent for. Any later it could get into their window.
    static let page: Duration = .milliseconds(400)
    /// How much of it is kept for giving their window back, so that the keys that were held come after that.
    static let end: Duration = .milliseconds(200)
    /// How long the browser may take to put it there after macOS has said that it is sent.
    private static let arriving: Duration = .milliseconds(100)
    private static let look: Duration = .milliseconds(10)
    /// How long their window may take to have the keys again.
    private static let returning: Duration = .milliseconds(100)

    /// What is known of the page once there is no more time for it.
    private struct Sent {
        let opener: pid_t
        /// Whether the app shows something else than before.
        let isThere: Bool
    }

    let mac: LoanMac
    let windows: AppWindows
    /// As macOS opens it: the browser puts it into whatever window of its own has the keys.
    let opens: Workspace.Open
    /// What the app shows in front. See `Workspace`.
    let view: @Sendable (pid_t) -> Workspace.View?
    let sleep: InputRunner.Sleep
    private let last = Last()

    init(
        mac: LoanMac, windows: AppWindows, opens: @escaping Workspace.Open, view: @escaping @Sendable (pid_t) -> Workspace.View?,
        sleep: @escaping InputRunner.Sleep = InputRunner.exactSleep
    ) {
        (self.mac, self.windows, self.opens, self.view, self.sleep) = (mac, windows, opens, view, sleep)
    }

    /// Nil if the app has no window that anything could get into.
    func theirs(in app: pid_t) throws -> AppWindows.Named? {
        do { return try windows.named(app) } catch { throw HandsFailure.theirWindow }
    }

    /// Throws `NeedsHands` while the person has not paused, and then nothing was done.
    func open(_ item: Workspace.Item, beside theirs: AppWindows.Named, in app: pid_t, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        // A full-screen window gets its next one on a desktop of its own, and the whole screen would go there.
        guard !theirs.isFullScreen else { throw HandsFailure.theirWindow }
        guard mac.canLend, !windows.isKeyboardTaken() else { throw NeedsHands() }
        let back = Once { await giveBack(theirs, in: app) }
        do {
            let effect = try await gate.holdsKeys {
                try await mac.holdingKeys(of: app, gate, back, first: { windows.bringUp(app, theirs.number) }) { hold in
                    if item.bringsItsOwnWindow { return try await openAlone(item, in: app, gate, hold) }
                    return try await openInANewWindow(item, beside: theirs, in: app, gate, hold)
                }
            }
            guard let effect else { throw NeedsHands() }  // they talk to Wisp, or something is done for them in between
            return effect
        } catch is LoanMac.NothingHeld { throw HandsFailure.theirWindow } catch is LoanMac.TimeIsUp {
            try gate.check()  // after a stop that is the reason
            throw HandsFailure.interrupted
        }
    }

    private func openInANewWindow(
        _ item: Workspace.Item, beside theirs: AppWindows.Named, in app: pid_t, _ gate: InputGate, _ hold: KeyHold
    ) async throws -> HandsEffect {
        let before = windows.shown(app), own = last.window(in: app, for: gate).flatMap { before.contains($0) && $0 != theirs.number ? $0 : nil }
        if let own { windows.bringUp(app, own) } else {
            let new = InputPlanner.steps(for: .key(Self.newWindow), aim: Aim())
            try await InputRunner(gate: gate, sleep: sleep).run(new)
        }
        let others = before.subtracting([own].compactMap { $0 })
        guard let empty = try await window(of: app, besides: others, gate, hold, until: Self.page) else { throw HandsFailure.theirWindow }
        let sent = try await send(item, to: app, gate, hold)
        // Some browsers are told to open every link in a window of its own.
        let window = sent.opener == app ? found(in: app, besides: others) ?? empty : nil
        if let window { last.note(window, in: app, for: gate) }
        // Until the page is there, the cursor is in the address field of an empty window.
        return sent.isThere ? .opened(sent.opener, window: window) : .notInSight(sent.opener, window: window)
    }

    /// A mail address opens a message of its own, and an empty one beside it would stay in the drafts.
    private func openAlone(_ item: Workspace.Item, in app: pid_t, _ gate: InputGate, _ hold: KeyHold) async throws -> HandsEffect {
        let before = windows.shown(app), answer = try await sends(item, gate, hold), new = try await window(of: app, besides: before, gate, hold, until: Self.end)
        guard let opener = try AppLauncher.opened(answer.withLock { $0 }) else { return .notInSight(app, window: new) }
        return new == nil && opener == app ? .notInSight(app) : .opened(opener, window: opener == app ? new : nil)
    }

    private func window(of app: pid_t, besides before: Set<Int>, _ gate: InputGate, _ hold: KeyHold, until rest: Duration) async throws -> Int? {
        while hold.left > rest {
            try gate.check()
            if let window = found(in: app, besides: before) { return window }
            try await sleep(Self.look)
        }
        return nil
    }

    /// The window that has the keys, if it was not there before.
    private func found(in app: pid_t, besides before: Set<Int>) -> Int? {
        do { return try windows.named(app).flatMap { before.contains($0.number) ? nil : $0.number } } catch {
            return nil  // it is busy with opening it, and is asked again
        }
    }

    private typealias Answer = OSAllocatedUnfairLock<Result<pid_t, any Error>?>

    private func sends(_ item: Workspace.Item, _ gate: InputGate, _ hold: KeyHold) async throws -> Answer {
        let answer = Answer(initialState: nil)
        try await MainActor.run {
            try gate.check()
            // Asked again right here: the main thread may have been busy.
            guard hold.left > Self.page else { throw HandsFailure.theirWindow }
            opens(item, false) { result in answer.withLock { $0 = result } }
        }
        return answer
    }

    /// Returns once the new window shows something else than before, or there is no more time to wait for it.
    private func send(_ item: Workspace.Item, to app: pid_t, _ gate: InputGate, _ hold: KeyHold) async throws -> Sent {
        let empty = view(app), answer = try await sends(item, gate, hold)
        while hold.left > Self.end {
            try gate.check()
            if let opener = try AppLauncher.opened(answer.withLock { $0 }), opener != app || view(app) != empty {
                try await sleep(Self.arriving)  // the change may only have been the name of the empty window
                return Sent(opener: opener, isThere: true)
            }
            try await sleep(Self.look)
        }
        return Sent(opener: app, isThere: false)
    }

    /// Their keys go to the window that the app names, so this waits until that is theirs again.
    private func giveBack(_ theirs: AppWindows.Named, in app: pid_t) async {
        for _ in 0..<Int(Self.returning / Self.look) {
            do { if try windows.named(app)?.number == theirs.number { return } } catch {
                // Busy. It is asked again.
            }
            windows.bringUp(app, theirs.number)
            do { try await sleep(Self.look) } catch {
                // The task was stopped. They get their window back all the same.
            }
        }
    }
}

private extension Workspace.Item {
    var bringsItsOwnWindow: Bool {
        if case let .link(url) = self { return url.scheme?.lowercased() == "mailto" }
        return false
    }
}

/// The window that the last page of a task went to. Every task has a gate of its own.
private final class Last: @unchecked Sendable {  // everything is guarded by `lock`
    private let lock = NSLock()
    private weak var gate: InputGate?
    private var place: (app: pid_t, window: Int)?

    func note(_ window: Int, in app: pid_t, for gate: InputGate) { lock.withLock { (self.gate, place) = (gate, (app, window)) } }

    func window(in app: pid_t, for gate: InputGate) -> Int? {
        lock.withLock { self.gate === gate && place?.app == app ? place?.window : nil }
    }
}

/// The windows of an app that the person uses. Closures, so that tests touch none.
struct AppWindows: Sendable {
    struct Named: Equatable, Sendable {
        /// The window server's.
        let number: Int
        var isFullScreen = false
    }

    /// The one with the keys. Nil when the app has none. Throws when it does not say.
    let named: @Sendable (pid_t) throws -> Named?
    /// The numbers of those on the screen.
    let shown: @Sendable (pid_t) -> Set<Int>
    /// Gives one of them the keys, over all others of the app.
    let bringUp: @Sendable (pid_t, Int) -> Void
    /// Whether a window of Wisp's own has the keyboard, as its panel does.
    let isKeyboardTaken: @Sendable () -> Bool

    static let live = AppWindows(
        named: { app in
            guard let window = try MacDesktop.root(of: app).handle(kAXFocusedWindowAttribute).map(MacDesktop.base) else { return nil }
            guard let number = WindowCalls.number(of: window.element) else { throw AccessError.unsupported }
            return Named(number: number, isFullScreen: try window.value(of: "AXFullScreen") as? Bool ?? false)
        },
        shown: { app in Set(WindowOrder.windows().filter { $0.app == app }.map(\.number)) },
        bringUp: { app, number in
            do { try MacDesktop.bringUp(number, of: app) } catch {
                // It is busy, and is told again.
            }
        },
        isKeyboardTaken: {
            do { return try MacDesktop().isKeyboardTaken() } catch { return true }  // nobody can say where the keys would go
        }
    )
}
