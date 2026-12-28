/// The hands for steps that the person has asked for a moment ago. Says when one is really done, and what became of opening something.
struct OpeningHands: HandsActing {
    let hands: any HandsActing
    /// Called right before anything is done. By then they have said yes, if it had to be asked.
    let onAct: @MainActor @Sendable () -> Void
    let onOpen: @MainActor @Sendable (HandsEffect) -> Void

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        await onAct()
        let effect = try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
        if command.standsAlone { await onOpen(effect) }
        return effect
    }

    func giveFront(to app: FrontApp) async { await hands.giveFront(to: app) }
    func takeKeys(through gate: InputGate) async throws -> Bool { try await hands.takeKeys(through: gate) }
    func comeForward() async { await hands.comeForward() }
    func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { try await hands.bringIntoSight(element, through: gate) }
    func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? { await hands.others(reachedBy: command, at: aim) }
    func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {
        await hands.taskBegins(at: moment, onReturn: onReturn)
    }
    func taskEnds() async { await hands.taskEnds() }
}

extension HandsEffect {
    /// The process that has opened something, or will show it, if that is known.
    public var opener: Int32? {
        switch self {
        case .done: nil
        case let .opened(app, _): app
        case let .notInSight(app, _): app
        }
    }

    /// The number of the window that it is in, if that is one of its own behind the one that the person uses in the same app.
    public var window: Int? {
        switch self {
        case .done: nil
        case let .opened(_, window): window
        case let .notInSight(_, window): window
        }
    }
}
