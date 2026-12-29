import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What a guide does when the person does or says something else.
@MainActor
final class GuideBetweenTests: GuideTestCase {
    private var guidesSlip: (AppState) -> String? { { $0.drawings.workSlips[.guide]?.words } }

    /// At the second step: "Export To" in the open menu.
    private func atExport(_ answers: String...) async throws -> AppState { try await atExport(answers) }
    private func atExport(_ answers: [String]) async throws -> AppState {
        let app = try wisp(Self.first)
        for text in answers { answer(text) }
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        return app
    }

    /// At the third step, which only Claude can go on from.
    private func atGIF(_ answers: String...) async throws -> AppState {
        let app = try await atExport(answers)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        return app
    }

    // MARK: Something else is done

    func testNobodyIsAskedWhileTheyRest() async throws {
        let app = try await atExport()
        let lists = cutter.lists
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertLessThanOrEqual(cutter.lists - lists, 2)
        XCTAssertEqual(label(app), "Export To")
        XCTAssertEqual(heard.all.count, 2, "It is silent")
        await app.shutdown()
    }

    func testAnotherAppInBetweenChangesNothing() async throws {
        let app = try await atExport()
        cutter.goesToMessages()
        try await eventually("the ring is out of sight") { app.drawings.keeper.guides?.isInSight == false }
        try await Task.sleep(for: .seconds(2))
        cutter.goesToMessages(false)
        try await eventually("it is back") { app.drawings.keeper.guides?.isInSight == true }
        XCTAssertEqual(label(app), "Export To")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertNotNil(guidesSlip(app))
        await app.shutdown()
    }

    /// The way back is known, so Claude is not needed for it.
    func testWhoeverClosesTheMenuIsShownItsTitleAgain() async throws {
        let app = try await atGIF()
        try await cutter.clicks(CGRect(x: 900, y: 600, width: 20, height: 20))
        try await shows("File", app)
        isRight(Layout.file, app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(heard.all.count, 3, "And nothing is said")
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        await app.shutdown()
    }

    /// A place says nothing without the window that it was in.
    func testAClickInAnotherAppIsNoStep() async throws {
        let app = try await atExport()
        cutter.goesToMessages()
        try await cutter.clicks(Layout.export)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(app.guide.course?.step?.name, "Export To")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Something has opened that is not the menu, so its title would be no help.
    func testTheWrongLineInAMenuIsForClaude() async throws {
        let app = try await atGIF(Self.astray)
        try await cutter.clicks(Layout.movie)
        try await shows("Close", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    /// Nobody has to click on "Export To": the menu behind it opens by itself.
    func testPointingAtAMenuIsEnough() async throws {
        let app = try await atExport()
        cutter.pointsAtExport()
        try await shows("GIF", saying: "And GIF.", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAWrongGuessIsShownToNobody() async throws {
        let guess = Self.first.replacingOccurrences(of: "item \"Export To\" \"Now", with: "item \"Share As\" \"Now")
        let app = try wisp(guess, Self.ring(Layout.export, "Export To") + "Export To, in the middle.\n@until click")
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", saying: "Export To, in the middle.", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertFalse(heard.all.contains("Now Export To, further down."))
        await app.shutdown()
    }

    func testWhoeverIsFasterThanTheRingIsNotHeldUp() async throws {
        let app = try wisp(Self.first)
        app.ask(Self.howTo)
        try await shows("File", app)
        try await cutter.clicks(Layout.file)
        try await cutter.clicks(Layout.export)
        try await shows("GIF", saying: "And GIF.", app)
        XCTAssertFalse(heard.all.contains("Now Export To, further down."))
        XCTAssertEqual(guidesSlip(app), "Make a GIF, step 3")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Its picture is old by then, and a ring from that would lie on something else.
    func testAClickWhileClaudeLooksMakesItLookAgain() async throws {
        let app = try await atGIF(Self.name, Self.astray)
        StubAPI.pace = 0.15
        try await cutter.clicks(Layout.gif)
        try await eventually("Claude looks") { StubAPI.questions.count == 2 }
        try await cutter.clicks(Layout.preview)
        try await shows("Close", app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertFalse(heard.all.contains("Short enough."))
        await app.shutdown()
    }

    func testAStepWithoutARingIsNoticedAsWell() async throws {
        let app = try await atGIF("Wait until it is finished.\n@until see \"Done\"", Self.done)
        try await cutter.clicks(Layout.gif)
        try await eventually("it waits", within: 8) { app.guide.watch?.step?.ends == [.see("Done")] }
        cutter.scene.withLock { ($0.place, $0.changedAt) = (.saved, .now) }
        try await eventually("it is over", within: 8) { app.guide.course == nil }
        XCTAssertEqual(StubAPI.questions.count, 3)
        await app.shutdown()
    }

    func testAWindowThatIsMovedTakesItsRingAlong() async throws {
        let app = try await atGIF(Self.name)
        try await cutter.clicks(Layout.gif)
        try await shows("Name", app)
        cutter.movesWindow(by: CGVector(dx: 50, dy: 20))
        try await eventually("it is at its place") { self.label(app) == "Name" && app.drawings.keeper.guides?.isInSight == true }
        await app.shutdown()
    }

    func testAClickBeforeTheVoiceIsDoneGoesOn() async throws {
        makeVoice = { [heard] in
            let voice = PatientSynthesizer()
            (voice.length, voice.onSpeak) = (4, { heard.add($0) })
            return voice
        }
        let app = try wisp(Self.first)
        app.ask(Self.howTo)
        try await eventually("the ring is there", within: 8) { self.label(app) == "File" && app.guide.watch?.step != nil }
        try await Task.sleep(for: .milliseconds(150))
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        await app.shutdown()
    }

    /// The ring is there as soon as its line is, and the rest of the answer takes another second.
    func testAClickBeforeTheAnswerIsWholeGoesOn() async throws {
        let app = try wisp()
        let lines = Self.first.components(separatedBy: "\n").map { $0 + "\n" }
        StubAPI.script([lines])
        StubAPI.pace = 0.3
        app.ask(Self.howTo)
        try await eventually("the ring is there", within: 8) { self.label(app) == "File" }
        XCTAssertNil(app.guide.watch?.step)
        try await cutter.clicks(Layout.file)
        try await shows("Export To", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAfterTwoLooksThatBroughtNothingItWaitsForAWord() async throws {
        let app = try await atGIF(Self.drag, Self.almost, Self.almost, Self.name)
        try await cutter.clicks(Layout.gif)
        try await shows("End", app)
        for length in [0.9, 0.8] {
            let count = heard.all.count
            try await cutter.drags(to: length)
            try await eventually("it was looked at", within: 8) { self.heard.all.count > count && app.phase == .idle }
        }
        XCTAssertEqual(StubAPI.questions.count, 4)
        try await cutter.drags(to: 0.7)
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertEqual(StubAPI.questions.count, 4, "It does not ask in circles")
        XCTAssertEqual(label(app), "End")
        app.ask("next")
        try await shows("Name", app)
        await app.shutdown()
    }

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
        try await shows("GIF", app)
        app.ask("how many more?")
        try await eventually("it says so") { self.heard.all.last?.contains("3") == true && app.phase == .idle }
        app.ask("one step back")
        try await shows("Export To", app)
        XCTAssertEqual(heard.all.filter { $0 == "Now Export To, further down." }.count, 2)
        XCTAssertEqual(guidesSlip(app), "Make a GIF, step 2")
        XCTAssertEqual(StubAPI.questions.count, 1)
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
        XCTAssertEqual(guidesSlip(app), "Add a title, step 1")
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
        XCTAssertNotNil(guidesSlip(app))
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
