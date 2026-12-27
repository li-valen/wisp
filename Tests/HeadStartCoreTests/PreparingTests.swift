import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// What happens while the user talks and nothing is sent.
@MainActor
final class PreparingTests: HeadStartTestCase {
    private var looks: [Moment] { work.log.filter { if case .look = $0.entry { return true } else { return false } }.map(\.at) }

    /// Wisp opens the connection and finds the displays by itself, and macOS may show a sign for every picture.
    func testAtTheKeyPressNothingIsDoneAtAll() async {
        start()
        headStart.pressed()
        await run(5000)
        XCTAssertEqual(work.entries, [])
    }

    /// A quick tap or another app's shortcut is over by then.
    func testNoPictureIsTakenBeforeTheKeysWereDownForLongEnough() async throws {
        start()
        headStart.pressed()
        headStart.heard("what is the capital of France")
        await run(349)
        XCTAssertEqual(work.entries, [])
        await run(600)
        XCTAssertEqual(looks, [.milliseconds(350)])
        XCTAssertEqual(work.asked.count, 1)
    }

    func testAPictureIsOnlyTakenForAQuestionThatMayGoOut() async {
        start()
        headStart.pressed()
        await say("what is this", from: 300)
        await run(9000)
        XCTAssertEqual(looks, [], "three words are no guess")
    }

    /// The one that the app takes anyway, so there is never a second one of the same moment.
    func testTheLookOfTheReleaseIsTheAppsOwn() async throws {
        start()
        headStart.pressed()
        await say("what is this", from: 300)
        await run(760)
        let own = Task { try await work.look() }
        headStart.released { try await own.value }
        await run(1060)
        let settled = try await settle(on: "What is this?")
        assertFresh(settled)
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertEqual(looks, [.milliseconds(760)])
        XCTAssertEqual(look(of: settled).number, 1)
    }

    /// However fresh the picture of the guess is: what the question is about is the screen as it is when the keys go up.
    func testThereIsAlwaysALookAtTheRelease() async throws {
        start()
        headStart.pressed()
        let last = await say("what is the capital of France", from: 300)
        let settled = try await finish(at: last + 260, with: "What is the capital of France?")
        assertEarly(settled, words: "what is the capital of France")
        XCTAssertEqual(looks.last, .milliseconds(last + 260))
        XCTAssertEqual(looks.count, 2)
    }

    func testAFailedEarlyLookIsTriedAgainAndOnlyTheLastFailureCounts() async throws {
        start()
        work.lookFailure = Lost()
        headStart.pressed()
        let last = await say("what is the capital of France", from: 300)
        await run(last + 400)
        XCTAssertEqual(troubles.count, 1)
        work.lookFailure = nil
        assertFresh(try await finish(at: last + 500, with: "hi"))

        work.lookFailure = Lost()
        headStart.pressed()
        await run(last + 2100)
        do {
            _ = try await finish(at: last + 2500, with: "hi")
            XCTFail("the look failed")
        } catch { XCTAssertTrue(error is Lost) }
    }

    func testTheConnectionIsOpenedAgainAfterALongHold() async throws {
        start()
        headStart.pressed()
        try await finish(at: 40_000, with: "hi")
        XCTAssertEqual(work.entries.filter { $0 == .connect }.count, 1)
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
        await run(1100)
        headStart.pressed()
        await say("what is the capital of France", from: 1101)
        await run(2350)
        XCTAssertEqual(headStart.looksInMemory, 1)
        let found = try await old.value
        let settled = try XCTUnwrap(found)
        XCTAssertEqual(look(of: settled).takenAt, .milliseconds(1000))
    }

    /// Element numbers in an answer are those of the look it is about, and no other look may change what they mean.
    func testOnlyTheLookThatGoesWithTheAnswerIsAdopted() async throws {
        for (words, asked) in [("what is this", 1), ("what is the capital of France", 1)] {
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

    /// The switch in the panel. The app then does just what it did before there was a head start.
    func testSwitchedOffItDoesNothingAtAll() async throws {
        start()
        work.apps = [AppName(name: "Notes", isRunning: true)]
        headStart.isOn = false
        headStart.pressed()
        await say("open notes and write a list", from: 300)
        await run(2900)
        headStart.released { throw Lost() }
        await run(3300)
        let answer = try await headStart.answer(to: "Open notes and write a list.")
        XCTAssertNil(answer)
        XCTAssertEqual(work.entries, [])
        XCTAssertEqual(headStart.record, GuessRecord())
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
        headStart.released()
        let answer = try await headStart.answer(to: "What is the capital of France?")
        XCTAssertNil(answer)
    }

    func testWithoutAConnectionForItNothingIsSentOrLookedAt() async throws {
        start()
        work.canGuess = false
        headStart.pressed()
        await say("what is the capital of France", from: 300)
        assertFresh(try await finish(at: 3000, with: "What is the capital of France?"))
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertEqual(looks, [.milliseconds(3000)])
    }
}

extension ScreenMark {
    func with(front: String? = nil, pointer: CGPoint? = nil, inputs: UInt32? = nil, isCircled: Bool = false) -> ScreenMark {
        ScreenMark(
            front: front ?? self.front, displays: displays, pointer: pointer ?? self.pointer, inputs: inputs ?? self.inputs,
            isCircled: isCircled
        )
    }
}
