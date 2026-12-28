import WispHandsCore

enum HandsNews: Sendable {
    case began(HandCommand, Aim)
    case ended(hasWorked: Bool)
    /// Nothing of it was done yet: it needs the mouse and keyboard, which the person is using.
    case postponed
}

/// Reports each command and how it went, so that Wisp knows by itself whether anything was done and does not have to believe Claude.
struct NotingHands: HandsActing {
    let hands: any HandsActing
    let note: @MainActor @Sendable (HandsNews) -> Void

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        await note(.began(command, aim))
        do {
            let effect = try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
            await note(.ended(hasWorked: true))
            return effect
        } catch let error as NeedsHands {
            await note(.postponed)
            throw error
        } catch {
            // Half of a text may have been typed.
            await note(.ended(hasWorked: false))
            throw error
        }
    }

    func giveFront(to app: WispHandsCore.FrontApp) async { await hands.giveFront(to: app) }
    func takeKeys(through gate: InputGate) async throws -> Bool { try await hands.takeKeys(through: gate) }
    func comeForward() async { await hands.comeForward() }
    func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { try await hands.bringIntoSight(element, through: gate) }
    func others(reachedBy command: HandCommand, at aim: Aim) async -> [WispHandsCore.FrontApp]? { await hands.others(reachedBy: command, at: aim) }
    func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {
        await hands.taskBegins(at: moment, onReturn: onReturn)
    }
    func taskEnds() async { await hands.taskEnds() }
}

extension HandsTools {
    func noting(_ note: @escaping @MainActor @Sendable (HandsNews) -> Void) -> HandsTools { with(hands: NotingHands(hands: hands, note: note)) }
}
