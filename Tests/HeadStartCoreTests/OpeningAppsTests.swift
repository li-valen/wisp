import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// The one thing that may happen before the release.
@MainActor
final class OpeningAppsTests: HeadStartTestCase {
    private func startWithNotes(isRunning: Bool) {
        start()
        work.apps = [AppName(name: "Notes", isRunning: isRunning), AppName(name: "Safari", isRunning: true)]
    }

    func testARunningAppComesForwardWhileTheUserTalks() async throws {
        startWithNotes(isRunning: true)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 1000)
        XCTAssertEqual(work.moment(of: .opened("Notes")), .milliseconds(last + 250 + 200))
        XCTAssertTrue(work.asked.isEmpty, "two words are no guess")
    }

    func testTheGuessWaitsForTheAppAndShowsIt() async throws {
        startWithNotes(isRunning: true)
        headStart.pressed()
        let last = await say("open notes and write a list", from: 300)
        let settled = try await finish(at: last + 1500, with: "Open Notes and write a list.")
        assertEarly(settled, words: "open notes and write a list")
        let opened = try XCTUnwrap(work.moment(of: .opened("Notes")))
        guard case let .early(guess) = settled else { return }
        XCTAssertGreaterThanOrEqual(guess.look.takenAt, opened)
    }

    /// Control and Option are down while the user talks, and some apps start in another way when they see that.
    func testAnAppThatIsNotRunningIsStartedWhenTheKeysAreUp() async throws {
        startWithNotes(isRunning: false)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 800)
        XCTAssertNil(work.moment(of: .opened("Notes")))
        assertFresh(try await finish(at: last + 800, with: "Open Notes."))
        XCTAssertEqual(work.moment(of: .opened("Notes")), .milliseconds(last + 1000))
    }

    func testAChangeOfMindBeforeTheReleaseStartsNothing() async throws {
        startWithNotes(isRunning: false)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 500)
        headStart.heard("open notes no wait don't")
        _ = try await finish(at: last + 900, with: "Open Notes. No, wait, don't.")
        await run(last + 4000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
    }

    /// The last words were said, but not yet recognized when the keys went up.
    func testAtTheReleaseTheFinalWordsDecideAboutANameAtTheEnd() async throws {
        for (final, opens) in [("Open Notes... no, don't.", false), ("Open Notes.", true)] {
            startWithNotes(isRunning: false)
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            headStart.voice(quietFor: nil)
            let last = await say("open notes", from: begin + 300)
            await run(last + 100)
            headStart.voice(quietFor: .zero)
            _ = try await finish(at: last + 150, with: final)
            XCTAssertNil(work.moment(of: .opened("Notes")), "not before the final words")
            await run(last + 3000)
            XCTAssertEqual(work.moment(of: .opened("Notes")), opens ? .milliseconds(last + 450 + 200) : nil, final)
        }
    }

    func testAnAppIsNotOpenedAnyMoreOnceTheHoldIsOver() async {
        startWithNotes(isRunning: false)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 800)
        headStart.released()
        await run(last + 850)
        headStart.stopAnswer()
        await run(last + 4000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
    }

    /// Photos would see that Option is down and offer another library, or come up in the middle of another app's shortcut.
    func testANewPressStopsAnAppOnItsWay() async throws {
        for isDecided in [false, true] {
            startWithNotes(isRunning: false)
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            let last = await say("open notes", from: begin + 300)
            await run(last + 200)
            headStart.released()
            let settling = isDecided ? Task { try await headStart.settle(on: "Open Notes.") } : nil
            await run(last + 380)
            XCTAssertNil(work.moment(of: .opened("Notes")))
            headStart.pressed()
            await run(last + 4000)
            XCTAssertNil(work.moment(of: .opened("Notes")), "\(isDecided)")
            if let settling {
                let settled = try await settling.value
                assertFresh(try XCTUnwrap(settled))
            }
        }
    }

    func testSwitchingItOffStopsAnAppOnItsWay() async {
        startWithNotes(isRunning: true)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 300)
        headStart.isOn = false
        await run(last + 4000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
    }

    /// The app of the last hold is not the one this hold waits for.
    func testNewsOfAnotherHoldsAppIsNotTakenForThisOnes() {
        let apps = [AppName(name: "Notes", isRunning: true)]
        var machine = HeadStartMachine(settings: .standard)
        var openings: [Int] = []
        func handle(_ event: HeadStartMachine.Event, _ milliseconds: Int) -> [HeadStartMachine.Effect] {
            let next = machine.handling(event, at: .milliseconds(milliseconds))
            machine = next.machine
            openings += next.effects.compactMap { if case .bringForward(let number, _) = $0 { return number } else { return nil } }
            return next.effects
        }
        let mark = ScreenMark(front: "1", displays: [], pointer: .zero, inputs: 0)
        for start in [0, 5000] {
            _ = handle(.pressed(HoldStart(mark: mark, mayGuess: true, apps: apps)), start)
            _ = handle(.heard("open notes and write a list"), start + 300)
            _ = handle(.woke(mark), start + 600)
        }
        XCTAssertEqual(openings.count, 2)
        XCTAssertEqual(handle(.appIsFront(openings[0], mark), 5700), [], "that was the app of the first hold")
        XCTAssertFalse(handle(.appIsFront(openings[1], mark.with(front: "2")), 5800).isEmpty)
    }

    func testOnlyOneAppIsOpenedInOneHold() async throws {
        startWithNotes(isRunning: true)
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 600)
        headStart.heard("open safari")
        await run(last + 2000)
        XCTAssertNotNil(work.moment(of: .opened("Notes")))
        XCTAssertNil(work.moment(of: .opened("Safari")))
    }

    func testAnAppThatDoesNotOpenIsReportedAndTheRestGoesOn() async throws {
        startWithNotes(isRunning: true)
        work.openFailure = Lost()
        headStart.pressed()
        let last = await say("open notes and write a list", from: 300)
        assertEarly(try await finish(at: last + 1500, with: "open notes and write a list"), words: "open notes and write a list")
        guard case .app? = troubles.first else { return XCTFail("the failure was not reported") }
    }

    func testNothingElseEverRunsEarly() async throws {
        start(reply: { _ in ScriptedWork.Reply("@do click e1\n@do type \"hello\"\n@do key return sends\n@do done \"Sent.\"\n") })
        work.apps = [AppName(name: "Mail", isRunning: true)]
        headStart.pressed()
        let last = await say("send the mail to Anna", from: 300)
        await run(last + 4000)
        XCTAssertEqual(work.asked.count, 1)
        XCTAssertTrue(heard.isEmpty)
        XCTAssertNil(work.moment(of: .opened("Mail")))
    }
}
