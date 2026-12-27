import CoreGraphics
import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// What must never go out early, and what makes an early answer worthless although its words and its picture are right.
@MainActor
final class NoGuessTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    // MARK: Words that are for the app itself

    func testNothingIsLookedAtSentOrOpenedWhileTheWordsMayBeForTheAppItself() async throws {
        start()
        work.apps = [AppName(name: "Notes", isRunning: true)]
        work.leaves = { $0.lowercased().hasPrefix("open notes and ideas") ? .none : .all }
        headStart.pressed()
        headStart.heard("open notes and ideas board")
        await run(4000)
        XCTAssertEqual(work.entries, [])
        headStart.released()
        await run(4300)
        assertFresh(try await settle(on: "Open notes and ideas board."))
        await run(9000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
        XCTAssertTrue(work.asked.isEmpty)
    }

    func testItGoesOutOnceOneMoreWordHasSettledThat() async throws {
        start()
        work.leaves = { $0 == "bring back the last" ? .none : .all }
        headStart.pressed()
        let last = await say("bring back the last", from: 300)
        await run(last + 800)
        XCTAssertTrue(work.asked.isEmpty)
        headStart.heard("bring back the last tab")
        assertEarly(try await finish(at: last + 2000, with: "Bring back the last tab."), words: "bring back the last tab")
    }

    func testAnAppIsNotOpenedForWordsThatMustNotActEvenIfTheyMayBeAsked() async throws {
        start()
        work.apps = [AppName(name: "Notes", isRunning: false)]
        work.leaves = { _ in EarlyLeave(mayAsk: true, mayOpen: false) }
        headStart.pressed()
        let last = await say("open notes and check my proof", from: 300)
        assertEarly(try await finish(at: last + 1500, with: "Open Notes and check my proof."), words: "open notes and check my proof")
        await run(last + 6000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
    }

    // MARK: Circles

    func testNothingGoesOutOnceSomethingIsCircled() async throws {
        start()
        headStart.pressed()
        work.screen = work.screen.with(isCircled: true)
        let last = await say(question, from: 300)
        await run(last + 3000)
        XCTAssertEqual(work.entries, [])
        assertFresh(try await finish(at: last + 3000, with: question))
        XCTAssertTrue(work.asked.isEmpty)
    }

    /// The pointer is back where it was, and nothing else tells.
    func testACircleTakesBackAGuessThatIsUnderWay() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 500)
        XCTAssertEqual(work.asked.count, 1)
        work.screen = work.screen.with(isCircled: true)
        await run(last + 751)
        XCTAssertNotNil(work.moment(of: .tookBack(question)))
        assertFresh(try await finish(at: last + 3000, with: question))
        XCTAssertEqual(work.asked.count, 1, "and none after it")
        XCTAssertEqual(headStart.record.screenChanged, 1)
    }

    // MARK: Whatever else goes with a question

    /// A board was closed or a list has changed, and no picture shows it.
    func testAGuessIsOnlyUsedIfTheQuestionWouldBeTheSameToTheLastWord() async throws {
        for changes in [true, false] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            work.attached = "a board"
            headStart.pressed()
            let last = await say(question, from: begin + 300)
            await run(last + 800)
            if changes { work.attached = "" }
            let settled = try await finish(at: last + 1500, with: question)
            if changes { assertFresh(settled) } else { assertEarly(settled, words: question) }
            XCTAssertEqual([headStart.record.right, headStart.record.screenChanged], changes ? [0, 1] : [1, 0])
            XCTAssertEqual(work.moment(of: .tookBack(question)) != nil, changes)
        }
    }

    /// The guess after the release has the picture of the release, but the rest can still change until the words are there.
    func testThatAlsoHoldsForAGuessWithTheLookOfTheRelease() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        headStart.released()
        await run(last + 260)
        XCTAssertEqual(work.asked.count, 1)
        guard case let .early(guess) = try await settle(on: question) else { return XCTFail("asked anew") }
        XCTAssertEqual(guess.look.takenAt, .milliseconds(last))
        XCTAssertNil(work.moment(of: .tookBack(question)))
    }

    /// An app remembers what it was asked early until it is told that nobody wants it.
    func testEveryGuessThatIsNotUsedIsTakenBackOnce() async throws {
        start()
        headStart.pressed()
        headStart.heard("one two three four")
        await run(700)
        headStart.heard("one two three four five")
        await run(2000)
        assertFresh(try await finish(at: 2000, with: "one two three four five six"))
        XCTAssertEqual(work.asked, ["one two three four", "one two three four five"])
        XCTAssertEqual(work.entries.filter { if case .tookBack = $0 { return true } else { return false } }, [
            .tookBack("one two three four"), .tookBack("one two three four five"),
        ])
    }

    // MARK: Which apps there are

    func testTheAppsAreOnlyLookedUpForWordsThatOpenSomething() async {
        final class Counter { var lookups = 0 }
        let counter = Counter()
        start()
        work.apps = [AppName(name: "Notes", isRunning: true)]
        work.onApps = { counter.lookups += 1 }
        headStart.pressed()
        await say("what is notes and how do I open it", from: 300)
        await run(4000)
        XCTAssertEqual(counter.lookups, 0)
        headStart.drop()
        headStart.pressed()
        await say("please open notes and", from: 5000)
        XCTAssertEqual(counter.lookups, 1, "once in a hold")
    }
}

/// Pictures that nobody may ever need.
@MainActor
final class FewLooksTests: HeadStartTestCase {
    func testSomebodyWhoPausesOftenGetsNoMoreThanAFewPictures() async throws {
        start()
        headStart.pressed()
        headStart.voice(quietFor: .zero)
        var said = "well what I mean is"
        for step in 0 ..< 12 {
            // The words change right before they would have rested, and the picture is out of date by the next time.
            await run(500 + step * 1000)
            said += " and"
            headStart.heard(said)
            await run(500 + step * 1000 + 200)
            said += " so"
            headStart.heard(said)
            work.screen = work.screen.with(inputs: UInt32(step))
        }
        let looks = work.entries.filter { if case .look = $0 { return true } else { return false } }.count
        XCTAssertLessThanOrEqual(looks, HeadStartSettings.looksPerHold)
        _ = try await finish(at: 13_000, with: said)
        XCTAssertEqual(work.entries.filter { if case .look = $0 { return true } else { return false } }.count, looks + 1, "and always the one of the release")
    }
}
