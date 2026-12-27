import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class EarlyBrainTests: XCTestCase {
    func testTheTurnAndTheReplyPassUnchanged() async throws {
        let scene = EarlyCheckScene()
        let brain = EarlyBrain(brain: FakeBrain(log: scene.log, reply: "Sure.\n@do click e2 sends\n"), check: scene.check)
        var reply = ""
        for try await chunk in try await brain.reply(to: EarlyCheckScene.turn(number: 3)) { reply += chunk }
        XCTAssertEqual(reply, "Sure.\n@do click e2 sends\n")
        XCTAssertEqual(scene.log.all, ["turn 3"])
    }

    func testTheLookRunsWhileClaudeWrites() async throws {
        let scene = EarlyCheckScene(takes: .milliseconds(250))
        let brain = EarlyBrain(brain: FakeBrain(log: scene.log), check: scene.check)
        _ = try await brain.reply(to: EarlyCheckScene.turn())
        XCTAssertEqual(scene.log.all, ["turn 1"], "asking Claude does not wait for the look")
        try await scene.clock.waitForSleepers(1)
        await scene.clock.advance(by: .milliseconds(250))
        let aim = try await scene.aim()
        XCTAssertEqual(aim.label, "1")
    }

    func testAnErrorFromClaudeGoesThrough() async throws {
        struct Offline: Error {}
        struct BrokenBrain: HandsBrain {
            func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> { throw Offline() }
        }
        let brain = EarlyBrain(brain: BrokenBrain(), check: EarlyCheckScene().check)
        do {
            _ = try await brain.reply(to: EarlyCheckScene.turn())
            XCTFail("there is no reply")
        } catch {
            XCTAssertTrue(error is Offline)
        }
    }
}
