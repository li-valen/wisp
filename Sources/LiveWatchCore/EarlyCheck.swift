import CoreGraphics
import WispHandsCore

/// Looks at the target of the click that will probably come while Claude is still writing.
///
/// It never acts, never asks and never says yes. All it can do is answer the loop's first `aim` of a turn sooner, and it does
/// so only if the display has not changed since. In every other case the loop gets the real look, as if this were not here.
public actor EarlyCheck: ElementListing {
    private struct Look {
        let number: Int
        let command: HandCommand
        let screens: [ScreenFrame]
        let result: Task<ReadyCheck?, Never>
    }

    private let listing: any ElementListing
    private let frames: any LiveFrames
    private let changes: any ChangeWatching
    private let clock: any WatchClock
    private let risk: @Sendable (HandStep, ActionContext) -> Risk?
    private let onRisk: @Sendable (Risk) -> Void
    /// The look of this turn, until the first `aim`. Kept in memory only.
    private var look: Look?
    private var lastNumber = 0

    /// `risk` is what the loop will go by. `onRisk` says that the loop will probably ask about this, so that the question can
    /// be laid out. It must not show anything: Claude has not asked for the click yet.
    public init(
        listing: any ElementListing, frames: any LiveFrames, changes: any ChangeWatching,
        clock: any WatchClock = SystemWatchClock(), risk: @escaping @Sendable (HandStep, ActionContext) -> Risk?,
        onRisk: @escaping @Sendable (Risk) -> Void = { _ in }
    ) {
        self.listing = listing
        self.frames = frames
        self.changes = changes
        self.clock = clock
        self.risk = risk
        self.onRisk = onRisk
    }

    /// Starts the look for a turn that is about to be sent to Claude, and returns without waiting for it.
    public func prepare(for turn: HandsTurn) {
        drop()
        guard let command = FirstClickGuess.command(for: turn.request, in: turn.look.list) else { return }
        lastNumber += 1
        let (number, screens) = (lastNumber, turn.look.screens)
        let result = Task { await check(command, on: screens, number: number) }
        look = Look(number: number, command: command, screens: screens, result: result)
    }

    public func begin() async {
        drop()
        await listing.begin()
    }

    public func read() async throws -> ElementList {
        try await listing.read()
    }

    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        if let ready = await take(command, on: screens), await isStillTrue(ready) { return ready.aim }
        try Task.checkCancellation()
        return try await listing.aim(command, on: screens)
    }

    // MARK: - Looking

    private func check(_ command: HandCommand, on screens: [ScreenFrame], number: Int) async -> ReadyCheck? {
        let readAt = clock.now
        let aim: Aim
        do {
            aim = try await listing.aim(command, on: screens)
        } catch {
            // Not lost: if Claude does ask for this click, the real look meets the same error and the loop hears of it.
            return nil
        }
        let risk = risk(HandStep(command), aim.context)
        if let risk, look?.number == number { onRisk(risk) }
        return ReadyCheck(command: command, aim: aim, risk: risk, readAt: readAt)
    }

    private func drop() {
        look?.result.cancel()
        look = nil
    }

    // MARK: - Handing out

    /// The first aim of a turn uses the look up, whatever it is for: after that something is done, and the screen is another.
    private func take(_ command: HandCommand, on screens: [ScreenFrame]) async -> ReadyCheck? {
        guard let look, look.command == command, look.screens == screens else {
            drop()
            return nil
        }
        // Still there while it is waited for, so that a new task can cancel it and `onRisk` is heard.
        let ready = await withTaskCancellationHandler {
            await look.result.value
        } onCancel: {
            look.result.cancel()
        }
        guard self.look?.number == look.number else { return nil }
        self.look = nil
        return ready
    }

    private func isStillTrue(_ ready: ReadyCheck) async -> Bool {
        guard clock.now - ready.readAt <= WatchTiming.checkAge, let point = ready.aim.point,
              let display = frames.displays.first(where: { $0.frame.contains(point) }) else { return false }
        return await changes.change(on: display.id, since: ready.readAt) == nil
    }
}
