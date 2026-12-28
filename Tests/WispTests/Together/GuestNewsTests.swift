import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// What the person hears while Claude Code is served: whatever is about their own windows, boards and clipboard. And what that one does not hear.
@MainActor
final class GuestNewsTests: DoorTogetherCase {
    /// Works for as long as the test wants. The person goes on with something else all the time.
    private final class SlowHands: NotedHands, @unchecked Sendable {
        nonisolated(unsafe) var onStep: @MainActor (HandCommand) async -> Void = { _ in }
        override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
            await onStep(command)
            return try await super.perform(command, aim: aim, through: gate)
        }
    }

    // MARK: - News

    /// It may have been a call.
    func testAnAppThatWentBackIsToldToThePersonAndNotToTheGuest() async throws {
        let hands = SlowHands(), app = try await open(hands)
        hands.onStep = { _ in app.wentBack(getpid()) }
        for wish in [DoorWish.steps(["key cmd+n"]), .ask("Make a new one")] {
            app.notice = nil
            if case .ask = wish { answer("Sure.\n@do key cmd+n\n@do done \"There is a new one.\"") }
            let end = await call(wish)
            XCTAssertFalse(end.hasFailed, end.text)
            XCTAssertTrue(app.notice?.hasSuffix("is behind your window.") == true, "\(app.notice ?? "nothing")")
            XCTAssertFalse(end.text.contains("is behind"), end.text)
            try await eventually("the guest has gone") { app.door.guest == nil }
        }
        await app.shutdown()
    }
}
