/// Asks right before each step whether it may be done there. For steps that somebody wants who is not the person.
public struct GuardedHands: HandsActing {
    /// Whoever else a step gets to. Nil when that cannot be found out.
    public typealias Others = @Sendable () async -> [FrontApp]?
    /// Why it must not be done, if it must not. It only looks for the others if it needs them: that takes a moment.
    public typealias Refusal = @MainActor @Sendable (HandCommand, Aim, Others) async -> HandsFailure?

    private let hands: any HandsActing
    private let refusal: Refusal

    public init(hands: any HandsActing, refusal: @escaping Refusal) { (self.hands, self.refusal) = (hands, refusal) }

    public func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    public func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        if let refusal = await refusal(command, aim, { [hands] in await hands.others(reachedBy: command, at: aim) }) { throw refusal }
        return try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
    }

    public func giveFront(to app: FrontApp) async { await hands.giveFront(to: app) }
    public func takeKeys(through gate: InputGate) async throws -> Bool { try await hands.takeKeys(through: gate) }
    public func comeForward() async { await hands.comeForward() }
    public func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { try await hands.bringIntoSight(element, through: gate) }
    public func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? { await hands.others(reachedBy: command, at: aim) }
    public func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {
        await hands.taskBegins(at: moment, onReturn: onReturn)
    }
    public func taskEnds() async { await hands.taskEnds() }
}

extension HandsTools {
    /// Goes right around the hands that act, and inside of everything else that is around them.
    public func guarded(_ refusal: @escaping GuardedHands.Refusal) -> HandsTools { with(hands: GuardedHands(hands: hands, refusal: refusal)) }
}
