import AppKit
import WispCore
import XCTest
@testable import Wisp

/// What is remembered of an answer, and when the slip is there. No window is opened here.
@MainActor
final class HandoverTests: XCTestCase {
    private static let twoSteps = """
    @step 1 640 312 "Share"
    Click Share up here.
    @step 2 655 488 "Export"
    Then pick Export.

    """
    nonisolated private static let spoken = "Click Share up here. Then pick Export."

    private var displays = TwoDisplays.all
    private var now = ContinuousClock.now
    private lazy var drawings = Drawings(displays: { [unowned self] in displays }, pointer: { CGPoint(x: 700, y: 500) })
    private var handover: Handover { drawings.handover }

    override func setUp() async throws {
        handover.canAct = { true }
        handover.now = { [unowned self] in now }
        handover.frontApp = { "Preview" }
    }

    /// A whole answer, until its voice has ended. Returns what goes in front of the question.
    @discardableResult
    private func answer(_ question: String, _ text: String, saying words: String = spoken, isDrawing: Bool = true) -> String? {
        let note = drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: isDrawing)
        _ = drawings.words(in: text) + drawings.finish()
        handover.answered(words)
        drawings.voiceEnded()
        return note
    }

    // MARK: The slip

    func testTheSlipComesForAHowToOnceTheVoiceHasEnded() throws {
        _ = drawings.begin(question: "How do I export this?", on: TwoDisplays.pictures(), isDrawing: true)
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

    func testMarksThatOnlyExplainGetNone() {
        answer("How do I get from here to the next line?", "@underline 640 312 200 \"This one\"\nBy linearity.\n")
        XCTAssertNil(handover.slip)
        answer("How do I export this?", "@underline 640 312 200 \"This one\"\n@circle 10 20 30 40 \"Share\"\nHere.\n")
        XCTAssertNotNil(handover.slip, "A control was marked as well")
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
            ("the first step", { self.handover.willAct() }), ("a click on Share", { self.handover.clicked(at: self.place(x: 640, y: 312)) }),
        ]
        for text in [Self.twoSteps, "@point 640 312 \"Share\"\nClick it.\n"] {
            for (name, end) in ends {
                answer("How do I export this?", text)
                XCTAssertNotNil(handover.slip, name)
                end()
                XCTAssertNil(handover.slip, name)
            }
        }
        answer("How do I export this?", Self.twoSteps)
        handover.clicked(at: place(x: 100, y: 900))
        XCTAssertNotNil(handover.slip, "That click was about something else")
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
        let note = try XCTUnwrap(drawings.begin(question: "Do it for me", on: TwoDisplays.pictures(), isDrawing: true))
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

    func testAnOpenBoardAndTheNoteGoTogether() throws {
        answer("How do I export this?", "@board flow \"Export\"\n@node a \"Open the menu\"\n@point 640 312 \"Share\"\nLike this.\n")
        let note = try XCTUnwrap(answer("Do it for me", "Sure.\n"))
        XCTAssertTrue(note.hasPrefix("The board that is open now"), note)
        XCTAssertTrue(note.contains("\n\nA note from Wisp"), note)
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
        _ = drawings.begin(question: "How do I export this?", on: TwoDisplays.pictures(), isDrawing: true)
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
        _ = drawings.begin(question: "Do it for me", on: TwoDisplays.pictures(), isDrawing: true)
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

    func testOnlyAHandoverWithoutAStepIsLeftUndone() {
        answer("How do I export this?", Self.twoSteps)
        XCTAssertFalse(handover.isLeftUndone)
        _ = drawings.begin(question: "Do it for me", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertTrue(handover.isLeftUndone)
        handover.willAct()
        XCTAssertFalse(handover.isLeftUndone)
    }

    // MARK: The hand on the mouse

    func testOnlyAClickOnTheSlipWaitsForTheHand() async throws {
        let began = ContinuousClock.now
        // The pointer moved last when the slip was clicked.
        handover.still = { began.duration(to: .now) }
        handover.onAccept = { [drawings] in _ = drawings.begin(question: $0, on: TwoDisplays.pictures(), isDrawing: true) }
        answer("How do I export this?", Self.twoSteps)
        handover.accept()
        let clicked = try await read(handover.resting(Self.stream("Sure.\n@do click e1\n"), before: "@do"))
        XCTAssertEqual(clicked, "Sure.\n@do click e1\n")
        XCTAssertGreaterThanOrEqual(began.duration(to: .now), .milliseconds(250))

        handover.still = {
            XCTFail("Nobody clicked")
            return .zero
        }
        answer("How do I export this?", Self.twoSteps)
        _ = drawings.begin(question: "Do it for me", on: TwoDisplays.pictures(), isDrawing: true)
        let spoken = try await read(handover.resting(Self.stream("@do click e1\n"), before: "@do"))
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

    /// A pixel of the laptop's picture on the desktop.
    private func place(x: Double, y: Double) -> CGPoint {
        CoordinateMapper.globalPoint(x: x, y: y, image: TwoDisplays.laptopPicture, displayFrame: TwoDisplays.laptop.frame)
    }
}
