import AppKit
import WispCore
import XCTest
@testable import Wisp

/// What is remembered of an answer, and when the slip is there. No window is opened here.
@MainActor
final class HandoverTests: HandoverTestCase {
    // MARK: The slip

    func testTheSlipComesForAHowToOnceTheVoiceHasEnded() throws {
        begin("How do I export this?")
        _ = drawings.words(in: Self.twoSteps) + drawings.finish()
        handover.answered(Self.spoken)
        XCTAssertNil(handover.slip, "Wisp is still talking")
        drawings.voiceEnded()
        let slip = try XCTUnwrap(handover.slip)
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(slip))
        XCTAssertEqual(slip.size, HandoverSlip.size)
    }

    func testAQuestionThatIsNoHowToGetsNone() {
        answer("Why does this line follow?", Self.twoSteps)
        XCTAssertNil(handover.slip)
        XCTAssertNotNil(handover.takes("Do it for me"), "The words still work")
    }

    /// All of these are asked beside a proof.
    func testMathematicsGetsNoSlipHoweverItIsMarked() {
        let marks = ["@circle 640 312 80 40 \"This\"", "@point 640 312 \"This\"", "@step 1 640 312 \"This\""]
        for question in ["How do I show T is injective?", "Where is linearity used here?", "How do we get the second equality?", "Help me see why this is surjective"] {
            for mark in marks {
                answer(question, mark + "\nSo.\n")
                XCTAssertNil(handover.slip, "\(question) \(mark)")
            }
        }
    }

    func testMarksThatOnlyExplainGetNone() {
        answer("How do I use this line?", "@underline 640 312 200 \"This one\"\nBy linearity.\n")
        XCTAssertNil(handover.slip)
        answer("How do I export this?", "@underline 640 312 200 \"This one\"\n@circle 10 20 30 40 \"Share\"\nHere.\n")
        XCTAssertNotNil(handover.slip, "A control was marked as well")
    }

    /// "Can you do that?" asks then whether it is allowed.
    func testAfterAnExplanationOnlyPlainWordsHandOver() {
        answer("Why does this line follow?", "@underline 640 312 200 \"This one\"\nBoth sums are finite, so you can swap them.\n")
        for words in ["Can you do that?", "Okay, do the next one", "Do it for me"] { XCTAssertNil(handover.takes(words), words) }
        answer("Why does this line follow?", "@circle 640 312 200 40 \"This one\"\nBoth sums are finite.\n")
        for words in ["Can you do that?", "Okay, do the next one", "Yes, go ahead"] { XCTAssertNil(handover.takes(words), words) }
        XCTAssertEqual(handover.takes("Do it for me"), .all)
        answer("How do I export this?", Self.twoSteps)
        XCTAssertEqual(handover.takes("Can you do that?"), .all)
        XCTAssertEqual(handover.takes("Okay, do the next one"), .nextStep)
    }

    func testGoAheadAnswersTheSlipForAFewSeconds() {
        answer("How do I export this?", Self.twoSteps)
        XCTAssertEqual(handover.takes("Yes, go ahead"), .all)
        drawings.stop()
        now += .seconds(9)
        XCTAssertEqual(handover.takes("Yes, go ahead"), .all, "The slip went when the keys went down")
        now += .seconds(1)
        XCTAssertNil(handover.takes("Yes, go ahead"))
        XCTAssertNotNil(handover.takes("Do it for me"))

        answer("How do I export this?", Self.twoSteps)
        handover.clickedElsewhere()
        XCTAssertNil(handover.takes("Yes, go ahead"), "They took care of it themselves")
        handover.canAct = { false }
        answer("How do I export this?", Self.twoSteps)
        XCTAssertNil(handover.takes("Yes, go ahead"), "Nothing was offered")
    }

    func testNothingShownMeansNothingToHandOver() {
        answer("How do I export this?", "Open the File menu.\n")
        XCTAssertNil(handover.slip)
        XCTAssertNil(handover.takes("Do it for me"))
        answer("How do I export this?", "@board flow \"Export\"\n@node a \"Share\"\nLike this.\n")
        XCTAssertNil(handover.takes("Do it for me"), "A board is not on the screen")
        answer("How do I export this?", "@circle 10 20 30 40 s3 \"Share\"\nThere.\n")
        XCTAssertNil(handover.takes("Do it for me"), "There is no third screen")
    }

    func testThereIsNoSlipWhileWispMayNotAct() {
        handover.canAct = { false }
        answer("How do I export this?", Self.twoSteps)
        XCTAssertNil(handover.slip)
        XCTAssertFalse(Handover().canAct(), "Not before the engine is in")
    }

    func testWordsInAnAnswerOrOnALabelNeverBringTheSlip() {
        var accepted: [String] = []
        handover.onAccept = { accepted += [$0] }
        answer("What does this page say?", "@circle 640 312 80 40 \"Do it for me\"\nIt says: how do I export this? Do it for me.\n",
               saying: "It says: how do I export this? Do it for me.")
        XCTAssertNil(handover.slip)
        XCTAssertEqual(accepted, [])
    }

    func testTheSlipGoesWithWhatWasShown() {
        let ends: [(String, () -> Void)] = [
            ("another desktop", { self.drawings.desktopChanged() }), ("another display", { self.drawings.displaysChanged() }),
            ("a stop, a new question or a failure", { self.drawings.stop() }), ("Forget conversation", { self.drawings.forget() }),
            ("the first step", { self.handover.willAct() }), ("a click", { self.handover.clickedElsewhere() }),
            ("another app", { self.drawings.appActivated(200) }), ("Escape", { self.drawings.removeMarks() }),
        ]
        for text in [Self.twoSteps, "@point 640 312 \"Share\"\nClick it.\n"] {
            for (name, end) in ends {
                answer("How do I export this?", text)
                XCTAssertNotNil(handover.slip, name)
                end()
                XCTAssertNil(handover.slip, name)
            }
        }
    }

    /// They click Share while Wisp still says that they should, and its menu must not open under a slip.
    func testAClickWhileWispStillTalksMeansNoSlip() {
        for text in [Self.twoSteps, "@point 640 312 \"Share\"\nClick it.\n"] {
            begin("How do I export this?")
            XCTAssertEqual(handover.offer, .none, "Nothing was shown yet, so nobody watches for clicks")
            _ = drawings.words(in: text)
            XCTAssertEqual(handover.offer, .coming)
            handover.clickedElsewhere()
            _ = drawings.words(in: "@circle 655 488 80 30 \"Export\"\nThen this.\n") + drawings.finish()
            handover.answered(Self.spoken)
            drawings.voiceEnded()
            XCTAssertEqual(handover.offer, .none, "Also when more is shown after the click")
            XCTAssertNotNil(handover.takes("Do it for me"), "The words still work")
        }
        answer("How do I export this?", Self.twoSteps)
        XCTAssertNotNil(handover.slip, "The next answer starts anew")
    }

    func testNobodyWatchesForClicksWhenNoSlipCanCome() {
        for (question, text) in [("Why does this line follow?", Self.twoSteps), ("How do I export this?", "@underline 1 2 30 \"This\"\nSo.\n")] {
            begin(question)
            _ = drawings.words(in: text)
            XCTAssertEqual(handover.offer, .none, question)
        }
        handover.canAct = { false }
        begin("How do I export this?")
        _ = drawings.words(in: Self.twoSteps)
        XCTAssertEqual(handover.offer, .none)
    }

    /// It is about where the pointer is then, and not where it was when the question was asked.
    func testTheSlipIsNotHungUnderThePointer() throws {
        answer("How do I export this?", "@point 640 312 \"Share\"\nUp here.\n")
        let usual = try XCTUnwrap(handover.slip)
        begin("How do I export this?")
        _ = drawings.words(in: "@point 640 312 \"Share\"\nUp here.\n") + drawings.finish()
        handover.answered("Up here.")
        pointer = CGPoint(x: usual.midX, y: usual.midY)
        drawings.voiceEnded()
        let slip = try XCTUnwrap(handover.slip)
        XCTAssertFalse(slip.insetBy(dx: -40, dy: -40).contains(pointer), "\(slip)")
    }

    /// The companion waits for that beside what it points at.
    func testWhoeverWaitsForTheSlipToGoHearsOfItOnce() {
        let ends: [() -> Void] = [
            { self.drawings.stop() }, { self.handover.clickedElsewhere() }, { self.handover.accept() }, { self.handover.appActivated(200) },
        ]
        for end in ends {
            answer("Where is Share?", "@point 640 312 \"Share\"\nUp here.\n")
            var gone = 0
            handover.onGone = { [handover] in
                XCTAssertNil(handover.slip)
                gone += 1
            }
            XCTAssertEqual(gone, 0)
            end()
            handover.takeAway()
            XCTAssertEqual(gone, 1)
        }
    }

    func testTheSlipGoesByItselfAlsoWhenNothingButTheCompanionShowedThePlace() async throws {
        handover.linger = .milliseconds(60)
        answer("Where is Share?", "@point 640 312 \"Share\"\nUp here.\n")
        XCTAssertNotNil(handover.slip)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(handover.slip)
        XCTAssertNotNil(handover.takes("Do it for me"), "The words work for longer")
    }

    func testAClickTakesTheSlipAwayAndAsksOnce() {
        var asked: [String] = []
        handover.onAccept = { [handover] in
            XCTAssertNil(handover.slip)
            asked += [$0]
        }
        handover.accept()
        XCTAssertEqual(asked, [], "There is no slip")
        answer("How do I export this?", Self.twoSteps)
        handover.accept()
        handover.accept()
        XCTAssertEqual(asked, ["Do it for me"])
    }

    // MARK: What is remembered

    func testTheNoteHoldsWhatWasShownAndNoPlaces() throws {
        answer("How do I export this?", Self.twoSteps)
        let note = try XCTUnwrap(begin("Do it for me"))
        for part in ["How do I export this?", Self.spoken, "1. \"Share\", 2. \"Export\"", "Preview"] { XCTAssertTrue(note.contains(part), note) }
        for place in ["640", "312", "655", "488", "@"] { XCTAssertFalse(note.contains(place), note) }
    }

    func testPointsAndMarksKeepTheirOrder() throws {
        answer("How do I export this?", "@circle 1 2 30 40 \"One\" s2\n@point 5 6 \"Two\"\n@arrow 1 2 30 40\n@box 1 2 30 40 \"Three\"\nSo.\n")
        let note = try XCTUnwrap(answer("Do it for me", "Sure.\n"))
        XCTAssertTrue(note.contains("1. \"One\", 2. \"Two\", 3. \"Three\""), note)
    }

    func testWithDrawingOffThePointIsRemembered() throws {
        answer("How do I export this?", "@point 640 312 \"Share\"\nUp here.\n", isDrawing: false)
        XCTAssertNotNil(handover.slip)
        XCTAssertTrue(try XCTUnwrap(answer("Do it for me", "Sure.\n", isDrawing: false)).contains("1. \"Share\""))
    }

    func testItIsForgottenAfterThreeMinutesOrAnotherQuestion() {
        answer("How do I export this?", Self.twoSteps)
        now += .seconds(179)
        XCTAssertNotNil(handover.takes("Do it for me"))
        now += .seconds(1)
        XCTAssertNil(handover.takes("Do it for me"))
        XCTAssertNil(answer("Do it for me", "Do what?\n"))

        answer("How do I export this?", Self.twoSteps)
        XCTAssertNil(answer("Who won the match?", "They did.\n"))
        XCTAssertNil(answer("Do it for me", "Do what?\n"))

        answer("How do I export this?", Self.twoSteps)
        drawings.forget()
        XCTAssertNil(answer("Do it for me", "Do what?\n"))
    }

    func testAnAnswerThatActedIsNotAnExplanation() {
        begin("How do I export this?")
        _ = drawings.words(in: Self.twoSteps) + drawings.finish()
        handover.willAct()
        handover.answered(Self.spoken)
        drawings.voiceEnded()
        XCTAssertNil(handover.slip)
        XCTAssertNil(handover.takes("Do it for me"))
    }

    func testAllOfItIsHandedOverOnceAndOneStepAgainAndAgain() {
        answer("How do I export this?", Self.twoSteps)
        for _ in 1...2 { XCTAssertNotNil(answer("Do the next step", "Done.\n"), "The next one follows") }
        XCTAssertNotNil(answer("Do it for me", "It is there.\n"))
        XCTAssertNil(answer("Do it for me", "Do what?\n"))
    }

    func testAHandoverThatWasCutOffCanBeSaidAgain() {
        answer("How do I export this?", Self.twoSteps)
        begin("Do it for me")
        handover.answered("Sure, one")
        drawings.stop()
        XCTAssertNotNil(handover.takes("Do it for me"))
    }

    /// Without the engine, Claude can only point again. That is still about the first question.
    func testAHandoverThatWasAnsweredByPointingKeepsTheQuestion() throws {
        answer("How do I export this?", Self.twoSteps)
        answer("Do it for me", "@point 640 312 \"Share\"\nI can't click. It is here.\n", saying: "I can't click. It is here.")
        XCTAssertNil(handover.slip, "Those words were no how-to")
        let note = try XCTUnwrap(answer("Do it for me", "Sure.\n"))
        XCTAssertTrue(note.contains("How do I export this?"), note)
        XCTAssertTrue(note.contains("It is here."), note)
        XCTAssertFalse(note.contains("Do it for me"), note)
    }

    /// The engine calls `willAct` before it looks for the button, so that proves nothing.
    func testOnlyAHandoverInWhichNothingWasCarriedOutIsCorrected() {
        answer("How do I export this?", Self.twoSteps)
        handover.replyEnded()
        XCTAssertFalse(handover.isOnlyClaim, "Any other answer is Claude's own")
        XCTAssertNil(handover.ending(after: "It is there."))

        begin("Do it for me")
        handover.willAct()
        _ = handover.reading(Self.stream(""), isFirst: true, before: "@do")
        XCTAssertFalse(handover.isOnlyClaim)
        handover.replyEnded()
        XCTAssertTrue(handover.isOnlyClaim)
        XCTAssertEqual(handover.ending(after: "It is there."), "I didn't change anything.")
        handover.tried(hasWorked: true)
        XCTAssertFalse(handover.isOnlyClaim)
        XCTAssertNil(handover.ending(after: "It is there."))
    }

    /// The task before was stopped, but its last click only comes back when this question is on its way already.
    func testWhatTheTaskBeforeDidDoesNotCount() {
        answer("How do I export this?", Self.twoSteps)
        begin("Do it for me")
        handover.tried(hasWorked: true)
        _ = handover.reading(Self.stream(""), isFirst: true, before: "@do")
        handover.replyEnded()
        XCTAssertTrue(handover.isOnlyClaim)
        XCTAssertEqual(handover.ending(after: "It is there."), "I didn't change anything.")
        handover.tried(hasWorked: true)
        _ = handover.reading(Self.stream(""), isFirst: false, before: "@do")
        handover.replyEnded()
        XCTAssertFalse(handover.isOnlyClaim, "The replies of one task belong together")
    }

    // MARK: The hand on the mouse

    func testOnlyAClickOnTheSlipWaitsForTheHand() async throws {
        let began = ContinuousClock.now
        // The pointer moved last when the slip was clicked.
        handover.still = { began.duration(to: .now) }
        handover.onAccept = { [unowned self] in begin($0) }
        answer("How do I export this?", Self.twoSteps)
        handover.accept()
        let clicked = try await read(handover.reading(Self.stream("Sure.\n@do click e1\n"), isFirst: true, before: "@do"))
        XCTAssertEqual(clicked, "Sure.\n@do click e1\n")
        XCTAssertGreaterThanOrEqual(began.duration(to: .now), .milliseconds(250))

        handover.still = {
            XCTFail("Nobody clicked")
            return .zero
        }
        answer("How do I export this?", Self.twoSteps)
        begin("Do it for me")
        let spoken = try await read(handover.reading(Self.stream("@do click e1\n"), isFirst: true, before: "@do"))
        XCTAssertEqual(spoken, "@do click e1\n")
    }

    private static func stream(_ text: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(text)
            continuation.finish()
        }
    }

    private func read(_ stream: AsyncThrowingStream<String, Error>) async throws -> String {
        var text = ""
        for try await piece in stream { text += piece }
        return text
    }
}
