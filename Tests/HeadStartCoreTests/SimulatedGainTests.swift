import HeadStartCore
import HeadStartFakes
import XCTest

/// Compares the same hold with and without a head start. The times are simulated.
@MainActor
final class SimulatedGainTests: XCTestCase {
    private func assertClose(_ one: Duration?, _ other: Duration, _ message: String = "", line: UInt = #line) throws {
        XCTAssertEqual(try XCTUnwrap(one, line: line) / .milliseconds(1), other / .milliseconds(1), accuracy: 5, message, line: line)
    }

    func testWithoutAHeadStartTheFirstTextComesAfterTranscriptAndRequest() async throws {
        let result = try await Scene.question(linger: .milliseconds(800)).play(isOn: false)
        try assertClose(result.firstText, .milliseconds(1060))
        XCTAssertEqual(result.requests.count, 1)
    }

    func testTheGainOfARightGuessGrowsWithTheTimeBetweenTheLastWordAndTheRelease() async throws {
        // Up to 250 ms the question only goes out after the release, with the picture of then, which takes 150 ms here. The words have come after the last
        // sound, so it waits for nothing else.
        for (linger, expected) in [(0, 910), (100, 910), (200, 910), (400, 610), (600, 410), (800, 300), (1500, 300)] {
            let result = try await Scene.question(linger: .milliseconds(linger)).play(isOn: true)
            try assertClose(result.firstText, .milliseconds(expected), "\(linger)")
            XCTAssertTrue(result.usedGuess)
            XCTAssertEqual(result.requests.count, 1)
            XCTAssertEqual(result.record.wasted, .none)
        }
    }

    func testAWrongGuessCostsTokensButNoTime() async throws {
        for scene in [Scene.importantWord, .lostConnection] {
            let (with, without) = (try await scene.play(isOn: true), try await scene.play(isOn: false))
            XCTAssertFalse(with.usedGuess, scene.name)
            XCTAssertEqual(with.requests.count, 2, scene.name)
            try assertClose(with.firstText, try XCTUnwrap(without.firstText), scene.name)
            XCTAssertEqual(with.spoken, without.spoken, scene.name)
        }
    }

    func testACorrectionIsAskedAsAWholeEvenRightAfterTheRelease() async throws {
        let result = try await Scene.correction.play(isOn: true)
        XCTAssertEqual(result.requests, ["delete the draft in Mail", "delete the draft in Mail no wait keep it"])
        XCTAssertTrue(result.usedGuess)
        XCTAssertEqual([result.record.right, result.record.wordsChanged], [1, 1])
        try assertClose(result.firstText, .milliseconds(910))
    }

    func testWithoutTheSoundASlowSpeakerUsesUpBothGuessesInMidSentence() async throws {
        let result = try await Scene.question(linger: .milliseconds(800)).play(isOn: true, hearsVoice: false)
        XCTAssertFalse(result.usedGuess)
        XCTAssertEqual(result.record.wordsChanged, 2)
    }

    func testASecondGuessCanStillBeRight() async throws {
        let result = try await Scene.pauseThenMore.play(isOn: true)
        XCTAssertTrue(result.usedGuess)
        XCTAssertEqual([result.record.right, result.record.wordsChanged], [1, 1])
        XCTAssertLessThan(try XCTUnwrap(result.firstText), .milliseconds(400))
    }

    func testAnAppThatWasNamedIsOnItsWayBeforeTheRelease() async throws {
        let linger = Duration.milliseconds(800)
        let running = try await Scene.task(linger: linger, notes: true).play(isOn: true)
        // The name was complete 2.3 s before the release, and had to rest for 0.25 s.
        XCTAssertLessThan(try XCTUnwrap(running.firstAction), .milliseconds(-1900))
        let notRunning = try await Scene.task(linger: linger, notes: false).play(isOn: true)
        try assertClose(notRunning.firstAction, .zero)
        let without = try await Scene.task(linger: linger, notes: true).play(isOn: false)
        XCTAssertGreaterThan(try XCTUnwrap(without.firstAction), .milliseconds(1060))
    }
}
