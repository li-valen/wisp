import WispHandsCore

/// Claude as before. On the way, `EarlyCheck` gets to know what was asked.
public struct EarlyBrain: HandsBrain {
    private let brain: any HandsBrain
    private let check: EarlyCheck

    public init(brain: any HandsBrain, check: EarlyCheck) {
        self.brain = brain
        self.check = check
    }

    public func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        await check.prepare(for: turn)
        return try await brain.reply(to: turn)
    }
}
