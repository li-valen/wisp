import WispHandsCore

/// The look at a target that comes before a click, done ahead of time for the click Claude will probably ask for.
///
/// It is only ever an answer to "what is there?", never a yes: whether to go ahead is still asked by the loop, about the step
/// Claude really wrote.
public struct ReadyCheck: Equatable, Sendable {
    /// Always a click on an element. Only the very same command may use it.
    public let command: HandCommand
    public let aim: Aim
    /// What the user will be asked about, or nil when the click is harmless or Wisp does not ask.
    public let risk: Risk?
    /// When the look began, not when it was done.
    public let readAt: ContinuousClock.Instant

    public init(command: HandCommand, aim: Aim, risk: Risk?, readAt: ContinuousClock.Instant) {
        self.command = command
        self.aim = aim
        self.risk = risk
        self.readAt = readAt
    }
}
