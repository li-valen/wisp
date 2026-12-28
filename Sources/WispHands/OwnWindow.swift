import ApplicationServices
import os
import WispHandsCore

/// Opens a page or folder in the app that the person is using right now, in a new window that ends up behind theirs. macOS alone would add a tab to
/// the window that they are writing in, over their text.
///
/// Their keys are held back meanwhile, as in a loan, but do not break it off: they come after it, in their own window.
struct OwnWindow: Sendable {
    /// Opens a new window in Safari, in browsers on Chromium, in Firefox and in the Finder.
    static let newWindow = KeyChord(.character("n"), .command)
    /// How much of a hold has to be left when the page is sent for. Any later it could get into their window.
    static let page: Duration = .milliseconds(400)
    /// How long the browser may take to put it there after macOS has said that it is sent.
    private static let arriving: Duration = .milliseconds(100)
    private static let look: Duration = .milliseconds(10)
    /// How long their window may take to have the keys again.
    private static let returning: Duration = .milliseconds(100)

    let mac: LoanMac
    let windows: AppWindows
    /// As macOS opens it: the browser puts it into whatever window of its own has the keys.
    let opens: Workspace.Open
    /// What the app shows in front. See `Workspace`.
    let view: @Sendable (pid_t) -> Workspace.View?
    var sleep = InputRunner.exactSleep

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
        let before = windows.shown(app)
        let back = Once { await giveBack(theirs, in: app) }
        do {
            return try await mac.holdingKeys(of: app, gate, back, first: { windows.bringUp(app, theirs.number) }) { hold in
                let runner = InputRunner(gate: gate, sleep: sleep)
                try await runner.run(InputPlanner.steps(for: .key(Self.newWindow), aim: Aim()))
                guard let fresh = try await window(of: app, besides: before, gate, hold) else { throw HandsFailure.theirWindow }
                let opener = try await send(item, to: app, gate, hold)
                // Some browsers are told to open every link in a window of its own.
                return .opened(opener, window: opener == app ? found(in: app, besides: before) ?? fresh : nil)
            }
        } catch is LoanMac.NothingHeld { throw HandsFailure.theirWindow }
    }

    private func window(of app: pid_t, besides before: Set<Int>, _ gate: InputGate, _ hold: KeyHold) async throws -> Int? {
        while hold.left > Self.page {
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

    /// Returns the process that has it, once the new window shows something else than before, or the time is over.
    private func send(_ item: Workspace.Item, to app: pid_t, _ gate: InputGate, _ hold: KeyHold) async throws -> pid_t {
        let empty = view(app), answer = OSAllocatedUnfairLock<Result<pid_t, any Error>?>(initialState: nil)
        try await MainActor.run {
            try gate.check()
            opens(item, false) { result in answer.withLock { $0 = result } }
        }
        while hold.left > .zero {
            try gate.check()
            if let opener = try AppLauncher.opened(answer.withLock { $0 }), opener != app || view(app) != empty {
                try await sleep(Self.arriving)  // the change may only have been the name of the empty window
                return opener
            }
            try await sleep(Self.look)
        }
        return app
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
            do {
                let window = try MacDesktop.windows(MacDesktop.root(of: app)).first { WindowCalls.number(of: $0.element) == number }
                window?.takeKeys()
                try window?.raise()
            } catch {
                // It is busy, and is told again.
            }
        },
        isKeyboardTaken: {
            do { return try MacDesktop().isKeyboardTaken() } catch { return true }  // nobody can say where the keys would go
        }
    )
}
