import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What a guide does when the person says something, or has Wisp do something.
@MainActor
final class GuideSaidTests: GuideTestCase {
    // MARK: Something is said

    func testAQuestionInBetweenKeepsTheGuide() async throws {
        let app = try await atExport("A GIF is a small film without sound.")
        app.ask("What is a GIF anyway?")
        try await eventually("it was answered") { self.heard.all.last == "A GIF is a small film without sound." && app.phase == .idle }
        XCTAssertTrue(try sent(1).prompt.contains("Make a GIF"), "Claude knows of the guide")
        XCTAssertEqual(label(app), "Export To")
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        await app.shutdown()
    }

    func testTheMarksOfAnAnswerInBetweenComeFirst() async throws {
        let app = try await atExport(Self.ring(CGRect(x: 270, y: 104, width: 80, height: 28), "Titles") + "Over there.")
        app.ask("Where are the titles?")
        try await eventually("it is marked") { app.drawings.screens.hasMarks }
        let seen = MarkWindows.layers(app.drawings.screens, kept: app.drawings.keeper.kept).filter(\.isInSight)
        XCTAssertEqual(seen.flatMap { $0.screen.shown.compactMap { $0.shown?.0 } }, ["Titles"])
        XCTAssertEqual(app.guide.course?.step?.name, "Export To")
        await app.shutdown()
    }

    func testBackAgainAndHowMany() async throws {
        let app = try await atGIF()
        app.ask("again")
        try await eventually("once more") { self.heard.all.filter { $0 == "And GIF." }.count == 2 }
        XCTAssertEqual(app.speaker.given, "And GIF.".letterCount, "No caption goes on with what was said before")
        try await shows("GIF", app)
        app.ask("how many more?")
        try await eventually("it says so") { self.heard.all.last?.contains("3") == true && app.phase == .idle }
        app.ask("one step back")
        try await shows("Export To", app)
        XCTAssertEqual(heard.all.filter { $0 == "Now Export To, further down." }.count, 2)
        XCTAssertEqual(slip(app), "Make a GIF, step 2")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// A page that was scrolled after the step is what "again" means, and "stop" is for an answer that was cut off.
    func testWordsThatMeanSomethingElseByThen() async throws {
        let app = try await atExport("It is a small film. It has no sound.")
        let scroll = try XCTUnwrap(app.instant.command(in: "scroll down"))
        app.instant.remember(scroll)
        XCTAssertNil(app.guideAnswer(to: Sentence(text: "again")))
        app.instant.forget()
        app.ask("What is a GIF?")
        try await eventually("it was answered") { self.heard.all.last == "It has no sound." }
        XCTAssertNil(app.guideAnswer(to: Sentence(text: "stop", hasStoppedAnswer: true)))
        XCTAssertNotNil(app.guide.course)
        XCTAssertNotNil(app.guideAnswer(to: Sentence(text: "stop the guide")))
        XCTAssertNil(app.guide.course)
        await app.shutdown()
    }

    func testStuckSendsANewPicture() async throws {
        let app = try await atGIF(Self.ring(Layout.gif, "GIF") + "It is the second line in the small menu.\n@until click")
        app.ask("I'm stuck")
        try await eventually("it helps", within: 8) { self.heard.all.last == "It is the second line in the small menu." }
        try await shows("GIF", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testStopEndsAllOfIt() async throws {
        let app = try await atExport()
        app.ask("stop the guide")
        XCTAssertNil(app.guide.course)
        XCTAssertNil(app.drawings.guideMark)
        XCTAssertNil(app.drawings.workSlips.shown)
        try await eventually("nobody listens") { self.cutter.listener == nil }
        XCTAssertFalse(app.guide.mayMean("next"))
        await app.shutdown()
    }

    func testTheButtonsOnTheSlipDoTheSame() async throws {
        let app = try await atExport()
        let buttons = try XCTUnwrap(app.drawings.workSlips.shown).buttons
        XCTAssertEqual(buttons.map(\.name), ["Back", "Next", "End the guide"])
        buttons[0].press()
        try await shows("File", app)
        app.drawings.workSlips.shown?.buttons[1].press()
        try await shows("Export To", app)
        app.drawings.workSlips.shown?.buttons[2].press()
        XCTAssertNil(app.guide.course)
        await app.shutdown()
    }

    func testAnotherGuideTakesItsPlace() async throws {
        let app = try await atExport("@guide \"Add a title\"\n" + Self.ring(CGRect(x: 270, y: 104, width: 80, height: 28), "Titles") + "Click Titles.\n@until click")
        app.ask("How do I add a title?")
        try await shows("Titles", app)
        XCTAssertEqual(slip(app), "Add a title, step 1")
        XCTAssertEqual(app.guide.course?.steps.count, 1)
        await app.shutdown()
    }

    // MARK: Lying down, and the switch

    func testItLiesDownAndIsTakenUpAgain() async throws {
        let app = try await atExport()
        app.guide.lieDown()
        XCTAssertNil(app.drawings.guideMark)
        XCTAssertNil(app.drawings.workSlips.shown)
        XCTAssertNil(app.guide.watch?.step)
        app.ask("continue")
        try await shows("Export To", app)
        XCTAssertNotNil(slip(app))
        app.guide.lieDown()
        app.guide.now = { .now + .seconds(3700) }
        XCTAssertFalse(app.guide.mayMean("continue"), "By then it means something else")
        await app.shutdown()
    }

    func testWithoutLookingAlongOnlyNextGoesOn() async throws {
        let app = try wisp(Self.first, looksAlong: false)
        app.ask(Self.howTo)
        try await eventually("the ring is there", within: 8) { self.label(app) == "File" && app.phase == .idle }
        XCTAssertNil(cutter.listener, "Nobody hears a click")
        try await cutter.clicks(Layout.file)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(label(app), "File")
        app.ask("next")
        try await eventually("the next one", within: 8) { self.label(app) == "Export To" }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testTurnedOffInTheMiddleItNoticesNothingMore() async throws {
        let app = try await atExport()
        app.defaults.set(false, forKey: Switch.lookAlong.rawValue)
        try await cutter.clicks(Layout.export)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(app.guide.course?.step?.name, "Export To")
        XCTAssertNil(cutter.listener)
        app.ask("next")
        try await eventually("the next one", within: 8) { self.label(app) == "GIF" }
        await app.shutdown()
    }

    /// The panel must not say that Wisp only looks when it is asked.
    func testThePanelSaysThatItLooksAlong() {
        XCTAssertEqual(LookPromise.words(isDoorOpen: false, isLookingAlong: false), "Wisp looks only when you ask.")
        for isDoorOpen in [false, true] { XCTAssertEqual(LookPromise.words(isDoorOpen: isDoorOpen, isLookingAlong: true), "Looks along until the guide is over.") }
    }

    // MARK: Wisp does it

    func testWhatClaudeIsToldOfWhoeverHandsSomethingOver() async throws {
        let app = try await atExport()
        for (words, part) in [
            ("Do this one for me", "the step at hand"), ("Do the next step", "the step at hand"), ("Do step two", "Do only that"), ("Do the rest", "what is left"),
            ("How do I add a title?", "that is a new guide"),
        ] { XCTAssertTrue(try XCTUnwrap(app.guideNote(for: words), words).contains(part), words) }
        for words in ["Okay", "Yes", "What is a GIF?"] { XCTAssertFalse(try XCTUnwrap(app.guideNote(for: words), words).contains("Now they want"), words) }
        app.guide.lieDown()
        XCTAssertEqual(app.guideNote(for: "How do I add a title?"), GuideNote.rules)
        await app.shutdown()
    }

    func testDoThisOneForMeDoesOneStepAndGoesOn() async throws {
        let app = try await atGIF("@do click e6\n@do done \"Done.\"", Self.drag)
        cutter.onDone = { [cutter] in cutter.scene.withLock { $0.place = .exporting } }
        app.ask("do this one for me")
        try await shows("End", app)
        XCTAssertEqual(cutter.performed.count, 1)
        XCTAssertEqual(app.guide.course?.step?.number, 4)
        XCTAssertTrue(try sent(1).prompt.contains("Do that one and no other"))
        await app.shutdown()
    }

    func testDoItForMeHandsOverTheRest() async throws {
        let app = try await atExport("@do click e3\n@do done \"Your GIF is saved.\"")
        XCTAssertEqual(app.drawings.handover.offer, .none, "Whoever is guided wants to do it")
        app.ask("do it for me")
        try await eventually("it was done", within: 8) { self.cutter.performed.count == 1 && app.phase == .idle }
        XCTAssertTrue(try sent(1).prompt.contains("what is left of it"))
        XCTAssertNil(app.guide.course)
        await app.shutdown()
    }

    func testAnyOtherTaskEndsIt() async throws {
        let app = try await atExport("@do click e1\n@do done \"Done.\"")
        app.ask("Send the mail to Anna")
        try await eventually("it was done", within: 8) { self.cutter.performed.count == 1 && app.phase == .idle }
        XCTAssertNil(app.guide.course)
        XCTAssertNil(app.drawings.workSlips.shown)
        await app.shutdown()
    }

    // MARK: Beside other things

    /// Hints hold back what a guide would show, so there is never both.
    func testHintsAndGuidesAreNeverOnTogether() async throws {
        let app = try await atExport()
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        XCTAssertFalse(app.wantsHints(for: "What is a GIF?", check: nil), "The guide goes on")
        app.ask("stop the guide")
        XCTAssertTrue(app.wantsHints(for: Self.howTo, check: nil))
        XCTAssertNil(app.guideNote(for: Self.howTo))
        app.defaults.set(false, forKey: Switch.hintsFirst.rawValue)
        XCTAssertNotNil(app.guideNote(for: Self.howTo))
        XCTAssertNil(app.guideNote(for: "What color is it?"))
        app.defaults.set(false, forKey: Switch.drawings.rawValue)
        XCTAssertNil(app.guideNote(for: Self.howTo), "Without marks there is nothing to guide with")
        await app.shutdown()
    }

    func testAnOrdinaryAnswerIsAsEver() async throws {
        let app = try wisp(Self.ring(CGRect(x: 270, y: 104, width: 80, height: 28), "Titles") + "Over there.")
        try await ask(app, "Where are the titles?")
        XCTAssertNil(app.guide.course)
        XCTAssertFalse(app.drawings.answer.isStep)
        XCTAssertNil(app.drawings.guideMark)
        XCTAssertNil(cutter.listener)
        await app.shutdown()
    }

    func testForgettingTheConversationEndsIt() async throws {
        let app = try await atExport()
        app.clearHistory()
        XCTAssertNil(app.guide.course)
        XCTAssertNil(app.drawings.guideMark)
        await app.shutdown()
    }
}
