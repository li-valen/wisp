import WispHandsCore

/// Reports how each command went, so that Wisp knows by itself whether anything was done and does not have to believe Claude.
struct NotingHands: HandsActing {
    let hands: any HandsActing
    let note: @MainActor @Sendable (_ hasWorked: Bool) -> Void

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        do {
            let effect = try await hands.perform(command, aim: aim, through: gate)
            await note(true)
            return effect
        } catch {
            // Half of a text may have been typed.
            await note(false)
            throw error
        }
    }
}

extension HandsTools {
    func noting(_ note: @escaping @MainActor @Sendable (_ hasWorked: Bool) -> Void) -> HandsTools {
        HandsTools(
            listing: listing, hands: NotingHands(hands: hands, note: note), settling: settling, watcher: watcher, poster: poster,
            prepare: prepare
        )
    }
}
