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
        XCTAssertEqual(work.entries, [.connect, .displays, .voice, .look(1)])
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
        let settled = try await old.value
        XCTAssertEqual(look(of: settled).takenAt, .milliseconds(1000))
    }

    /// Element numbers in an answer are those of the look it is about, and no other look may change what they mean.
    func testOnlyTheLookThatGoesWithTheAnswerIsAdopted() async throws {
        for (words, asked) in [("what is this", 2), ("what is the capital of France", 2)] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            let last = await say(words, from: begin + 300)
            let settled = try await finish(at: last + 1500, with: words)
            let adopted = work.entries.filter { if case .adopted = $0 { return true } else { return false } }
            XCTAssertEqual(adopted, [.adopted(look(of: settled).number)], words)
            XCTAssertEqual(look(of: settled).number, asked, words)
            XCTAssertGreaterThanOrEqual(work.entries.filter { if case .look = $0 { return true } else { return false } }.count, asked)
        }
    }

    func testATypedQuestionFindsTheDisplaysAnew() async throws {
        start()
        let looking = Task { try await headStart.lookNow() }
        await run(200)
        let look = try await looking.value
        XCTAssertEqual(work.entries, [.displays, .look(1), .adopted(1)])
        XCTAssertEqual(look.number, 1)
    }

    func testSwitchedOffItOnlyOpensTheConnectionAndFindsTheDisplays() async throws {
        start(settings: HeadStartSettings(isOn: false))
        work.apps = [AppName(name: "Notes", isRunning: true)]
        headStart.pressed()
        await say("open notes and write a list", from: 300)
        await run(2900)
        XCTAssertEqual(work.entries, [.connect, .displays], "what Wisp does without a head start")
        assertFresh(try await finish(at: 3000, with: "Open notes and write a list."))
        XCTAssertEqual(work.entries, [.connect, .displays, .look(1), .adopted(1)])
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
