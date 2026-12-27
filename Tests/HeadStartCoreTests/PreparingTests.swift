import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// What happens while the user talks and nothing is sent.
@MainActor
final class PreparingTests: HeadStartTestCase {
    func testEverythingIsMadeReadyAtKeyPressAndNothingIsSent() async {
        start()
        headStart.pressed()
        await run(100)
        XCTAssertEqual(work.entries, [.connect, .voice, .look(1)])
    }

    func testAFastReleaseSendsNothingEarlyAndUsesTheLookThatIsReady() async throws {
        start()
        headStart.pressed()
        await say("what is this", from: 300)
        await run(400)
        let settled = try await finish(at: 760, with: "What is this?")
        assertFresh(settled)
        XCTAssertTrue(work.asked.isEmpty)
    }

    func testFourWordsAndAFastReleaseSendNothingEarly() async throws {
        start()
        headStart.pressed()
        let last = await say("open notes and write", from: 300)
        assertFresh(try await finish(at: last + 200, with: "Open notes and write."))
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertEqual(headStart.record.sent, 0)
    }

    func testALookThatWentStaleIsTakenAgainAtRelease() async throws {
        start()
        headStart.pressed()
        await say("what is this", from: 300)
        let settled = try await finish(at: 2000, with: "What is this?")
        guard case let .fresh(look) = settled else { return XCTFail("used a guess") }
        XCTAssertEqual(look.takenAt, .milliseconds(2000))
    }

    func testAFreshLookIsNotTakenTwiceUnlessTheScreenChanged() async throws {
        for hasScrolled in [false, true] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            await run(begin + 400)
            if hasScrolled { work.screen = work.screen.with(inputs: 1) }
            let settled = try await finish(at: begin + 450, with: "hi")
            guard case let .fresh(look) = settled else { return XCTFail("used a guess") }
            XCTAssertEqual(look.number, hasScrolled ? 2 : 1)
        }
    }

    func testAFailedEarlyLookIsTriedAgainAndOnlyTheLastFailureCounts() async throws {
        start()
        work.lookFailure = Lost()
        headStart.pressed()
        await run(300)
        XCTAssertEqual(troubles.count, 1)
        work.lookFailure = nil
        guard case .fresh = try await finish(at: 500, with: "hi") else { return XCTFail("used a guess") }

        work.lookFailure = Lost()
        headStart.pressed()
        await run(1100)
        do {
            _ = try await finish(at: 1500, with: "hi")
            XCTFail("the look failed")
        } catch { XCTAssertTrue(error is Lost) }
    }

    func testTheConnectionIsOpenedAgainAfterALongHold() async throws {
        start()
        headStart.pressed()
        try await finish(at: 40_000, with: "hi")
        XCTAssertEqual(work.entries.filter { $0 == .connect }.count, 2)
    }

    func testNoPictureIsKeptOnceTheQuestionIsAnswered() async throws {
        start()
        for isAbandoned in [false, true] {
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            await run(begin + 1000)
            if isAbandoned { headStart.drop() } else { _ = try await finish(at: begin + 1000, with: "hi") }
            XCTAssertEqual(headStart.looksInMemory, 0)
        }
    }

    func testANewHoldKeepsItsLooksWhenTheOldQuestionGetsItsOwn() async throws {
        start()
        headStart.pressed()
        await run(1000)
        headStart.released()
        let old = Task { try await headStart.settle(on: "hi") }
        await run(1149)
        headStart.pressed()
        await run(1400)
        XCTAssertEqual(headStart.looksInMemory, 1)
        let result = await old.result
        XCTAssertThrowsError(try result.get())
    }

    func testSwitchedOffItOnlyLooksAtRelease() async throws {
        start(settings: HeadStartSettings(isOn: false))
        work.apps = [AppName(name: "Notes", isRunning: true)]
        headStart.pressed()
        await say("open notes and write a list", from: 300)
        await run(2900)
        XCTAssertTrue(work.entries.isEmpty)
        assertFresh(try await finish(at: 3000, with: "Open notes and write a list."))
        XCTAssertEqual(work.entries, [.look(1)])
    }

    func testSwitchingItOffDuringAHoldTakesBackTheGuess() async throws {
        start()
        headStart.pressed()
        await say("what is the capital of France", from: 300)
        await run(1900)
        XCTAssertEqual(work.asked.count, 1)
        headStart.isOn = false
        await run(2000)
        XCTAssertNotNil(work.moment(of: .cancelled("what is the capital of France")))
        assertFresh(try await finish(at: 2100, with: "What is the capital of France?"))
    }

    func testWithAnotherConnectionItGetsReadyButNeverGuesses() async throws {
        start()
        work.canGuess = false
        headStart.pressed()
        await say("what is the capital of France", from: 300)
        assertFresh(try await finish(at: 3000, with: "What is the capital of France?"))
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertTrue(work.entries.contains(.connect))
    }
}

extension ScreenMark {
    func with(front: String? = nil, pointer: CGPoint? = nil, inputs: UInt32? = nil) -> ScreenMark {
        ScreenMark(
            front: front ?? self.front, displays: displays, pointer: pointer ?? self.pointer, inputs: inputs ?? self.inputs
        )
    }
}
