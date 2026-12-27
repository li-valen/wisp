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
