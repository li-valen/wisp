import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Wisp's own windows and words while it acts: the panel, the question before a risky step, and how to stop it. No window opens here.
@MainActor
final class StandingBackTests: HandsTestCase {
    // MARK: - The panel

    /// The mouse is free while Wisp asks, so the panel may be open again. The approved step must not land in it.
    func testThePanelGoesAgainAfterAYes() async throws {
        answer(Self.answerToSend)
        let hands = NotedHands()
        let app = try app(hands)
        saysYes = true
        var performed: [Int] = []
        app.onAct = { performed += [hands.performed.count] }
        try await ask(app, "Send it")
        XCTAssertEqual(performed, [0, 0], "at the first step, and once more before the step that was allowed")
        await app.shutdown()
    }

    /// The next question is being typed while Claude thinks. Without the panel the rest of the words would go into Mail.
    func testTheFirstStepWaitsForSomebodyWhoIsTyping() async throws {
        answer("@do key a\n@do done \"Typed.\"")
        let hands = NotedHands()
        let app = try app(hands)
        var wentAt: ContinuousClock.Instant?
        app.onAct = { wentAt = .now }
        app.drawings.isPanelTyping = true
        app.ask("Type")
        var typedAt = ContinuousClock.now
        for word in ["and", "and then", "and then send"] {
            app.typed.text = word
            typedAt = .now
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(hands.performed, [], word)
        }
        try await finish(app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertGreaterThanOrEqual(typedAt.duration(to: try XCTUnwrap(wentAt)), TypedQuestion.pause)
        XCTAssertEqual(app.typed.text, "and then send", "nothing of it is lost")
        await app.shutdown()
    }

    func testAnEmptyFieldHoldsNothingUp() async throws {
        answer("@do key a\n@do done \"Typed.\"")
        let app = try app(NotedHands())
        app.drawings.isPanelTyping = true
        app.typed.text = "Type"
        let start = ContinuousClock.now
        try await ask(app, try XCTUnwrap(app.typed.take()))
        XCTAssertEqual(app.lastReply, "Typed.")
        // The voice and the companion take some seconds, and that is all.
        XCTAssertLessThan(start.duration(to: .now), .seconds(8))
        await app.shutdown()
    }

    // MARK: - How to stop it

    func testTheFirstTaskEverSaysHowToStopIt() async throws {
        let hands = NotedHands(commandTime: .milliseconds(200))
        let app = try app(hands)
        answer("@do key a\n@do done \"Typed.\"", "@do key b\n@do done \"Typed.\"")
        var notices: [String] = []
        let watch = app.$notice.sink { if let words = $0 { notices += [words] } }
        defer { watch.cancel() }
        try await ask(app, "Type")
        XCTAssertEqual(notices, ["Press Esc twice to stop me.", "Typed."])
        try await ask(app, "Type again")
        XCTAssertEqual(notices.count, 3, "once ever")
        await app.shutdown()
    }

    func testTheSwitchSaysWhatItAsksAbout() throws {
        let tip = try XCTUnwrap(Switch.askBeforeRisky.tip(in: try settings()))
        for word in ["sends", "deletes", "pays", "your details", "Esc twice"] { XCTAssertTrue(tip.contains(word), word) }
    }

    // MARK: - The question before a risky step

    /// It opens where the pointer may be, right before a click that was meant for something else.
    func testAClickInTheFirstMomentIsNoYes() {
        let click = AnswerClick(shownAt: 10)
        XCTAssertFalse(click.counts(at: 10.9))
        XCTAssertTrue(click.counts(at: 11))
    }

    /// Whoever is about to click something else must not hit it. It keeps its usual place if that is free, and else moves no further than it has to.
    func testItNeverComesUpUnderThePointer() {
        let area = CGRect(x: 0, y: 0, width: 1500, height: 900), size = CGSize(width: 320, height: 120)
        let usual = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: CGPoint(x: 20, y: 20)), size: size)
        XCTAssertEqual(usual.origin, CGPoint(x: 590, y: 546))
        for x in stride(from: 0.0, through: 1500, by: 50) {
            for y in stride(from: 0.0, through: 900, by: 30) {
                let pointer = CGPoint(x: x, y: y)
                let frame = CGRect(origin: RiskWindow.origin(for: size, in: area, awayFrom: pointer), size: size)
                XCTAssertFalse(frame.insetBy(dx: -20, dy: -20).contains(pointer), "\(pointer)")
                XCTAssertTrue(area.contains(frame), "\(pointer)")
                if !usual.insetBy(dx: -40, dy: -40).contains(pointer) { XCTAssertEqual(frame, usual, "\(pointer)") }
            }
        }
    }

    /// On a display that is hardly larger than the slip there is no place beside the pointer.
    func testWithoutRoomBesideThePointerItKeepsItsPlace() {
        let area = CGRect(x: 0, y: 0, width: 330, height: 130)
        let origin = RiskWindow.origin(for: CGSize(width: 320, height: 120), in: area, awayFrom: CGPoint(x: 160, y: 60))
        XCTAssertEqual(origin, CGPoint(x: 5, y: 7))
    }

    func testTheQuestionComesUpOnTheScreenOfTheStep() {
        let pointer = CGPoint(x: 100, y: 100)
        let there = RiskQuestion(risk: .send, app: "Mail", name: "Send", place: CGPoint(x: 2000, y: 50))
        XCTAssertEqual(RiskPanel.place(of: there, pointer: pointer, mainHeight: 900), CGPoint(x: 2000, y: 850))
        XCTAssertEqual(RiskPanel.place(of: RiskQuestion(risk: .send, app: "Mail", name: "Send"), pointer: pointer, mainHeight: 900), pointer)
    }

    // MARK: - After a check of a proof

    /// "Close this" means the tab, and "fix it for me" may mean something else on the screen. Neither may end in a "sure" and nothing.
    func testWhatFollowsACheckMayBeSomethingToDo() async throws {
        let app = try app(NotedHands())
        for (question, mayAct) in [("Close this", true), ("Continue", true), ("Fix it for me", true), ("Next gap", false), ("Fix the gap", false)] {
            let check = ProofWords.request(in: question, isOpen: true) == nil ? nil : "The note."
            XCTAssertEqual(app.mayAct(on: question, check: check, latex: nil), mayAct, question)
        }
        XCTAssertFalse(app.mayAct(on: "Check my proof", check: "The note.", latex: nil))
        await app.shutdown()
    }

    func testATabCanBeClosedRightAfterACheck() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        answer("The second line does not follow.", "Sure.\n@do key cmd+w\n@do done \"It is closed.\"")
        try await ask(app, "Check my proof")
        try await ask(app, "Close this")
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(app.lastReply, "Sure. It is closed.")
        XCTAssertTrue(try sent(1).prompt.contains("controls"))
        await app.shutdown()
    }
}
