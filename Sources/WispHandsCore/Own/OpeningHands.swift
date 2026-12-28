import Foundation

/// The hands for steps that the person has asked for a moment ago. An app that they open comes to the front, unless they have gone on with something
/// else since: then it opens behind that.
struct OpeningHands: HandsActing {
    let hands: any HandsActing
    let person: Person
    /// When they asked: the keys went up, or Return was pressed.
    let askedAt: ContinuousClock.Instant
    /// Called right before anything is done. By then they have said yes, if it had to be asked.
    let onAct: @MainActor @Sendable () -> Void
    /// Gets what became of opening something.
    let onOpen: @MainActor @Sendable (HandsEffect) -> Void

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        await onAct()
        guard command.standsAlone else { return try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate) }
        let hasGoneOn = person.sinceInput() < askedAt.duration(to: .now)
        let effect = try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront && !hasGoneOn, through: gate)
        await onOpen(effect)
        return effect
    }

    func giveFront(to app: FrontApp) async { await hands.giveFront(to: app) }
    func takeKeys(through gate: InputGate) async throws -> Bool { try await hands.takeKeys(through: gate) }
    func comeForward() async { await hands.comeForward() }
    func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { try await hands.bringIntoSight(element, through: gate) }
    func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? { await hands.others(reachedBy: command, at: aim) }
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
