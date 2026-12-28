import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with the voice on: what stands beside the ember while Wisp talks, and what takes it away.
@MainActor
final class CaptionQuestionTests: WrittenTestCase {
    private static let circle = "@circle 800 450 100 50 \"Here\"\n"
    private static let login = "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Your page\" result\n@edge a b\n"
    private static let mail = "@board text \"To Anna\"\n@text \"Friday works.\"\n@text \"I will bring the slides along.\"\n"

    private func shown(_ app: AppState) -> String? { app.speaker.paper.slip?.text.lines.joined(separator: " ") }

    /// The URL loading system holds back a short beginning, and then all of it would come at once.
    private static let start = String(repeating: "\n", count: 700)

    /// Notes every time that a caption stands there together with something of the answer.
    private func noteOverlaps(in app: AppState) -> () -> Int {
        var count = 0
        app.drawings.$screens.sink { [weak app] in if $0.contains(where: { !$0.seen.isEmpty }), app?.speaker.paper.slip != nil { count += 1 } }.store(in: &watching)
        app.drawings.$boards.sink { [weak app] in if !$0.isEmpty, app?.speaker.paper.slip != nil { count += 1 } }.store(in: &watching)
        return { count }
    }

    // MARK: Nothing to see

    func testAnAnswerThatOnlyTalksHasItsWordsBesideTheEmber() async throws {
        let app = try app(voice: patientVoice(0.3))
        StubAPI.answer = ["It is open until nine. ", "On Sundays only until six."]
        app.ask("When does it close?")
        try await finish(app)
        XCTAssertEqual(captioned, ["It is open until nine.", "On Sundays only until six."])
        XCTAssertEqual(spoken, captioned)
        XCTAssertEqual(written, [])
        try await eventually("the last one goes by itself") { app.speaker.paper.slip == nil }
        await app.shutdown()
    }

    /// The person's own words make way first, and are never there together with the answer.
    func testAfterASpokenQuestionTheAnswerTakesThePlaceOfItsWords() async throws {
        let app = try app(voice: patientVoice(0.4))
        (StubAPI.answer, StubAPI.pace) = ([Self.start, "", "It is open", " until nine."], 0.35)
        try await talk(app)
        try await eventually("it shows what it understood") { app.speaker.paper.slip?.isQuestion == true }
        XCTAssertEqual(captioned, [])
        try await finish(app)
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(captioned, ["It is open until nine."])
        XCTAssertEqual(slips.map(\.isQuestion), [true, false])
        await app.shutdown()
    }

    func testWithDrawingOffThereAreCaptionsButNotBesideAPlaceThatIsShown() async throws {
        let app = try app(voice: patientVoice(0.3))
        app.defaults.set(false, forKey: Switch.drawings.rawValue)
        StubAPI.answer = [Self.circle, "It is the round one."]
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(captioned, ["It is the round one."])
        StubAPI.answer = ["@point 800 450 \"Save\"\n", "It is right here."]
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(captioned, ["It is the round one."], "The ember and its label show that")
        await app.shutdown()
    }

    /// What is left of the answer before says nothing about this one.
    func testABoardFromBeforeIsNoReasonToSayNothing() async throws {
        let app = try app(voice: patientVoice(0.3))
        StubAPI.answer = [Self.login, "You sign in, and then your page is there."]
        app.ask("How does signing in work?")
        try await finish(app)
        XCTAssertEqual(captioned, [])
        XCTAssertEqual(app.drawings.boards.count, 1)
        StubAPI.answer = ["It takes about a second."]
        app.ask("How long does that take?")
        try await finish(app)
        XCTAssertEqual(captioned, ["It takes about a second."])
        XCTAssertEqual(app.drawings.boards.count, 1)
        await app.shutdown()
    }

    // MARK: Something to see

    func testAnAnswerThatDrawsFirstHasNone() async throws {
        for lines in [Self.circle, Self.login, "@point 800 450 \"Save\"\n", Self.mail] {
            let app = try app(voice: patientVoice(0.2))
            StubAPI.answer = [lines, "It is the round one. ", "Click it once."]
            app.ask("Where is Save?")
            try await finish(app)
            XCTAssertEqual(captioned, [], lines)
            XCTAssertEqual(spoken.suffix(2), ["It is the round one.", "Click it once."])
            XCTAssertNil(app.speaker.paper.slip)
            await app.shutdown()
        }
    }

    func testWordsThatComeBeforeADrawingGiveWayToIt() async throws {
        for lines in [Self.circle, Self.login, "@point 800 450 \"Save\"\n", Self.mail] {
            let app = try app(voice: patientVoice(0.7))
            let before = captioned.count
            let overlaps = noteOverlaps(in: app)
            (StubAPI.answer, StubAPI.pace) = ([Self.start, "There are two of them. ", "The first one is easy to miss.\n", lines, "Click it once."], 0.5)
            app.ask("Where is Save?")
            try await eventually("the first words stand there") { self.captioned.count > before }
            try await eventually("something is drawn") { app.drawings.isShowing && !app.drawings.isAboutToShow }
            XCTAssertNil(shown(app), lines)
            try await finish(app)
            XCTAssertEqual(captioned.last, "The first one is easy to miss.", lines)
            XCTAssertFalse(captioned.contains("Click it once."), lines)
            XCTAssertEqual(overlaps(), 0, lines)
            await app.shutdown()
        }
    }

    /// "Sure, here it is for you.", and the long line of the mail is only complete once that was said. The last words of the voice stay a while.
    func testTheLastWordsOfTheVoiceGiveWayAsWell() async throws {
        for lines in [Self.circle, Self.login, Self.mail] {
            let app = try app(voice: patientVoice(0.6))
            let before = captioned.count, overlaps = noteOverlaps(in: app)
            (StubAPI.answer, StubAPI.pace) = ([Self.start, "Sure, here it is for you.\n", lines, "Shall I change anything?"], 1)
            app.ask("Write a mail to Anna")
            try await eventually("something is drawn", within: 10) { app.drawings.isShowing && !app.drawings.isAboutToShow }
            XCTAssertEqual(captioned.dropFirst(before), ["Sure, here it is for you."], lines)
            XCTAssertNil(shown(app), lines)
            try await finish(app)
            XCTAssertEqual(overlaps(), 0, lines)
            await app.shutdown()
        }
    }

    /// In pieces, as the plan sends them: the caption would stand there for 0.1 s. A board comes at once, and a mark only with the words after it.
    func testTheRestOfALineIsAwaitedBecauseItMayDraw() async throws {
        for (lines, words) in [(Self.login, []), (Self.circle, ["There are two of them.", "The first one is easy to miss."])] {
            let app = try app(voice: patientVoice(2)), before = captioned.count
            (StubAPI.answer, StubAPI.pace) = ([Self.start, "There are two of them. The fir", "st one is easy to miss.\n" + lines, "Click it once."], 0.1)
            app.ask("Where is Save?")
            try await finish(app)
            XCTAssertEqual(captioned.dropFirst(before), words[...], lines)
            XCTAssertTrue(app.drawings.hasDrawn)
            await app.shutdown()
        }
    }

    /// The voice begins with the words up to the comma.
    func testTheFirstSentenceStandsThereAsAWhole() async throws {
        let app = try app(voice: patientVoice(0.7))
        (StubAPI.answer, StubAPI.pace) = ([Self.start, "Dana Whitlock wrote it, ", "according to the byline ", "under the headline. She is a biologist."], 0.05)
        app.ask("Who wrote this?")
        try await finish(app)
        XCTAssertEqual(spoken.first, "Dana Whitlock wrote it,")
        XCTAssertEqual(captioned, ["Dana Whitlock wrote it, according to the byline under the headline.", "She is a biologist."])
        await app.shutdown()
    }

    /// The line that draws is on its way when the first word is heard. A caption would be gone again at once.
    func testALineThatIsOnItsWayKeepsTheCaptionDown() async throws {
        let app = try app(voice: patientVoice(1.2))
        (StubAPI.answer, StubAPI.pace) = ([Self.start, "It takes two steps.\n", "@board flow \"Login\"\n@node a", " \"Sign in\" start\n", "This is the first."], 0.15)
        app.ask("How does signing in work?")
        try await finish(app)
        XCTAssertEqual(captioned, [])
        XCTAssertTrue(app.drawings.hasDrawn)
        await app.shutdown()
    }

    /// Nothing is said after it, so the mark belongs to the words before it, which are being said.
    func testAMarkAtTheEndKeepsTheCaptionOfItsWordsDown() async throws {
        let app = try app(voice: patientVoice(1.2)), overlaps = noteOverlaps(in: app)
        (StubAPI.answer, StubAPI.pace) = ([Self.start, "It is the round one.\n", "@circle 800 450", " 100 50 \"Here\"\n"], 0.15)
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(captioned, [])
        XCTAssertEqual(overlaps(), 0)
        XCTAssertTrue(app.drawings.isShowing)
        await app.shutdown()
    }

    func testClosingTheBoardBringsTheWordsBackWhileWispStillTalks() async throws {
        let app = try app(voice: patientVoice(1.5))
        StubAPI.answer = [Self.login, "First you type your name. ", "Then the page looks it up. ", "And then you are in."]
        app.ask("How does signing in work?")
        try await eventually("it talks") { !spoken.isEmpty && !app.drawings.boards.isEmpty }
        XCTAssertNil(shown(app))
        app.drawings.close(try XCTUnwrap(app.drawings.boards.first).id)
        try await eventually("the words are there") { self.shown(app) != nil }
        XCTAssertEqual(captioned.first, "First you type your name.")
        try await finish(app)
        XCTAssertEqual(captioned, ["First you type your name.", "Then the page looks it up.", "And then you are in."])
        await app.shutdown()
    }

    // MARK: A task

    private static func steps(_ lines: String...) -> [String] {
        lines.map { $0.replacing("@do", with: StepMark.ofThisLaunch.text) + "\n" }
    }

    func testATaskSaysWhatItDoesBesideTheEmber() async throws {
        let hands = NotedHands()
        let app = try app(hands: hands, voice: patientVoice(0.4))
        StubAPI.answer = Self.steps("Sure, I am making a new message for you now.", "@do key cmd+n", "Now I fill it in.", "@do type \"Hi\"", "@do done \"It is there.\"")
        app.ask("Make a new message")
        try await finish(app)
        XCTAssertEqual(captioned, ["Sure, I am making a new message for you now.", "Now I fill it in.", "It is there."])
        XCTAssertEqual(hands.performed.count, 2)
        XCTAssertEqual(app.notice, "It is there.")
        await app.shutdown()
    }

    /// Marks go before a step, because they would sit on the wrong thing then.
    func testWordsComeBackOnceAStepHasTakenTheMarksAway() async throws {
        let app = try app(hands: NotedHands(), voice: patientVoice(1.2))
        StubAPI.answer = ["@point 800 450 \"Save\"\n", "It is this one here. "] + Self.steps("@do key cmd+s", "I have pressed it for you.", "@do done \"All of it is saved.\"")
        app.ask("Save this for me")
        try await finish(app)
        XCTAssertEqual(spoken.count, 3)
        XCTAssertEqual(captioned.last, "All of it is saved.")
        await app.shutdown()
    }

    // MARK: What Wisp says by itself

    /// It begins a moment after it was asked.
    private func askWisp(_ app: AppState, _ sentence: String) async throws {
        app.ask(sentence)
        try await eventually("it answers") { app.phase != .idle }
        try await finish(app)
    }

    func testWhatWispSaysByItselfStandsThereOnce() async throws {
        let app = try app(voice: patientVoice(0.4))
        var bubbles: [String] = []
        app.$notice.compactMap { $0 }.sink { [weak app] in if app?.speaker.shows($0) == false { bubbles += [$0] } }.store(in: &watching)
        try await askWisp(app, "Hints first.")
        XCTAssertEqual(captioned, ["Hints first is on."])
        XCTAssertEqual(bubbles, [], "or the same words would hang there twice")
        XCTAssertEqual(app.notice, "Hints first is on.", "The panel has it all the same")
        app.defaults.set(false, forKey: Switch.captions.rawValue)
        try await askWisp(app, "Hints first off")
        XCTAssertEqual(captioned.count, 1)
        XCTAssertEqual(bubbles, ["Hints first is off."], "Without captions it stands there as it always did")
        await app.shutdown()
    }

    // MARK: The panel

    /// It has the whole answer once that is here. The sentence that is being said then stays to its end.
    func testWhatStandsInTheOpenPanelNeedsNoCaption() async throws {
        let app = try app(voice: patientVoice(0.8))
        app.isPanelOpen = true
        app.drawings.panelFrame = { CGRect(x: 1100, y: 200, width: 320, height: 740) }
        (StubAPI.answer, StubAPI.pace) = ([Self.start, "It is open until nine. ", "On Sundays until six. ", "It is closed on Mondays."], 0.15)
        app.ask("When does it close?")
        try await finish(app)
        XCTAssertEqual(captioned, ["It is open until nine."])
        XCTAssertEqual(spoken.count, 3)
        try await askWisp(app, "Hints first.")
        XCTAssertEqual(captioned.count, 1, "and its first line has what Wisp says by itself")
        app.isPanelOpen = false
        await app.shutdown()
    }

    private func answerInThePanel(_ words: String...) async throws -> AppState {
        let app = try app(voice: patientVoice(3))
        app.isPanelOpen = true
        app.drawings.panelFrame = { CGRect(x: 1100, y: 200, width: 320, height: 740) }
        StubAPI.answer = words
        app.ask("When does it close?")
        try await eventually("it is read there") { !app.lastReply.isEmpty && !self.spoken.isEmpty }
        try await Task.sleep(for: .milliseconds(100))
        return app
    }

    /// Whoever clicks into a document closes it.
    func testClosingThePanelBringsTheWordsUp() async throws {
        let app = try await answerInThePanel("It is open until nine.")
        XCTAssertNil(shown(app))
        app.isPanelOpen = false
        XCTAssertEqual(shown(app), "It is open until nine.", "in the middle of the last sentence")
        await app.shutdown()
    }

    /// The settings can stand where the answer was.
    func testMoreInThePanelBringsThemUpAsWell() async throws {
        let app = try await answerInThePanel("It is open until nine.")
        XCTAssertNil(shown(app))
        app.isShowingMore = true
        try await eventually("the words are there") { self.shown(app) == "It is open until nine." }
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Its first line says how to stop a task then.
    func testDuringATaskThePanelDoesNotHaveWhatWispSaysByItself() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.notice = "It is there."
        XCTAssertTrue(app.speaker.captions.isInPanel("It is there."))
        app.isActing = true
        XCTAssertFalse(app.speaker.captions.isInPanel("It is there."))
        app.isActing = false
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Its end is below the edge of the screen then, and the answer is there.
    func testAPanelThatScrollsDoesNotCount() async throws {
        let app = try app(voice: patientVoice(0.4))
        app.isPanelOpen = true
        app.drawings.panelFrame = { CGRect(x: 1100, y: 78, width: 320, height: 865) }
        StubAPI.answer = ["It is open until nine. ", "On Sundays until six."]
        app.ask("When does it close?")
        try await finish(app)
        XCTAssertEqual(captioned.count, 2)
        app.isPanelOpen = false
        await app.shutdown()
    }

    // MARK: Stopping

    func testEscTakesItAwayAtOnce() async throws {
        let app = try app(voice: patientVoice(5))
        StubAPI.answer = ["It is open until nine."]
        app.ask("When does it close?")
        try await eventually("it stands there") { self.shown(app) != nil }
        XCTAssertTrue(app.drawings.onSilence())
        XCTAssertNil(shown(app))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(shown(app))
        await app.shutdown()
    }

    /// The keys may only be tapped, or a scroll may come, so the voice waits and its words stay. Once it is a question they go.
    func testAHoldTakesItAwayOnceItIsAQuestion() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [.init("Where", 900 ... 1000), .init("is", 1000 ... 1100)]), voice: patientVoice(5))
        StubAPI.answer = ["It is open until nine."]
        app.ask("When does it close?")
        try await eventually("it stands there") { self.shown(app) != nil }
        app.beginListening()
        XCTAssertNotNil(shown(app))
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertNotNil(shown(app))
        try await eventually("it is a question") { self.shown(app) == nil }
        app.abandonListening()
        XCTAssertNil(shown(app))
        await app.shutdown()
    }

    func testTheNextQuestionDoesNotFindTheLastWords() async throws {
        let app = try app(voice: patientVoice(0.3))
        StubAPI.answer = ["It is open until nine."]
        app.ask("When does it close?")
        try await finish(app)
        XCTAssertNotNil(shown(app), "They stay a moment longer")
        app.ask("And on Sundays?")
        XCTAssertNil(shown(app))
        try await finish(app)
        await app.shutdown()
    }
}
