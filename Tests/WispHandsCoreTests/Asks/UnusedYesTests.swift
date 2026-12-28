import XCTest
@testable import WispHandsCore

/// A yes counts for the next try only if nothing of the step has arrived anywhere. A click that broke off may have sent the mail.
@MainActor
final class UnusedYesTests: XCTestCase {
    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "To Anna")

    /// The step fails with this in the first turn, and Claude sends it again in the second.
    private func questions(after failure: any Error) async throws -> Int {
        let kit = LoopKit(), stage = ScriptedStage(), mail = mail, tries = CallLog()
        var asked = 0
        stage.onConfirm = { _ in
            asked += 1
            return true
        }
        let listing = ScriptedListing { _, _ in Aim(context: ActionContext(app: mail, kind: .button, name: "Send")) }
        let brain = StreamingBrain(log: kit.log) { turn, write in write(turn.number < 3 ? "@do click e1 sends\n" : "There.") }
        let hands = ScriptedHands(log: kit.log) { _, _, _ in
            tries.add("try")
            if brain.turns.count < 2 { throw failure }
        }
        let limits = HandsLimits(patience: .milliseconds(10))
        _ = try await kit.loop(brain, listing: listing, hands: hands, stage: stage, limits: limits).run("Send it")
        XCTAssertGreaterThanOrEqual(tries.all.count, 2)
        return asked
    }

    func testABrokenOffClickIsAskedAboutAnew() async throws {
        let count = try await questions(after: HandsFailure.interrupted)
        XCTAssertEqual(count, 2)
    }

    func testOneThatHasNotBegunIsNot() async throws {
        let count = try await questions(after: NeedsHands())
        XCTAssertEqual(count, 1)
    }
}
