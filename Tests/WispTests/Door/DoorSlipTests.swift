import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// Nothing is said for somebody at the door, so a slip has to say who uses the Mac, for as long as that takes.
@MainActor
final class DoorSlipTests: DoorAppCase {
    private func slip(_ app: AppState) -> String? { app.speaker.paper.slip?.text.lines.joined(separator: " ") }

    func testItStaysWhileATaskGoesOn() async throws {
        answer("Sure.\n@do key cmd+n\n@do done \"There.\"")
        let hands = NotedHands()
        hands.slows = { _ in .milliseconds(700) }
        let app = try openApp(hands, cues: NotedCues())
        let running = begin(.ask("Make a new message"))
        try await eventually("it acts") { app.isActing }
        try await eventually("the slip says who and what") { self.slip(app) == "Claude Code: “Make a new message”" }
        let first = app.speaker.paper.slip?.id
        while app.isActing {
            XCTAssertEqual(app.speaker.paper.slip?.id, first, "It never moves or changes")
            try await Task.sleep(for: .milliseconds(20))
        }
        _ = await running.value
        XCTAssertNil(slip(app), "It is over")
        try await over(app)
        await app.shutdown()
    }

    func testStepsHaveOneToo() async throws {
        let notes = WispHandsCore.FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries")
        let shown = [
            ["key cmd+n", "type \"Milk\"", "key cmd+s"]: "Claude Code: 3 steps in Notes", ["key cmd+n"]: "Claude Code: 1 step in Notes",
            ["open \"Preview\"", "key cmd+f"]: "Claude Code: 2 steps in Preview", ["open \"https://example.com/a\"", "wait"]: "Claude Code: 2 steps",
        ]
        for (lines, words) in shown {
            let hands = OneApp(notes)
            hands.slows = { _ in .milliseconds(400) }
            let app = try openApp(hands, cues: NotedCues())
            let running = begin(.steps(lines))
            try await eventually(words) { app.isActing && self.slip(app) == words }
            _ = await running.value
            XCTAssertNil(slip(app))
            await app.shutdown()
        }
    }

    /// The question before a risky step says it as well, and stands right there.
    func testItStepsAsideForTheQuestion() async throws {
        for wish in [DoorWish.ask("Send it"), .steps(["wait 0.5", "click e1", "wait 0.5"])] {
            saysYes = true
            answer("One moment.\n@do wait 0.5\n@do click e1\n@do wait 0.5\n@do done \"Sent.\"")
            let app = try openApp(cues: NotedCues())
            _ = await call(.look)
            var (before, during): (String?, String?) = (nil, "not asked")
            let watching = app.speaker.paper.$slip.sink { if let words = $0?.text.lines.joined(separator: " ") { before = before ?? words } }
            onAsked = { during = app.speaker.paper.slip.map { "\($0)" } }
            let running = begin(wish)
            try await eventually("they were asked") { !self.questions.isEmpty }
            XCTAssertEqual(before?.hasPrefix("Claude Code: "), true, "\(wish)")
            XCTAssertNil(during, "\(wish)")
            try await eventually("it is there again") { self.slip(app)?.hasPrefix("Claude Code: ") ?? false }
            _ = await running.value
            watching.cancel()
            onAsked = {}
            questions = []
            await app.shutdown()
        }
    }

    func testStoppingTakesItAway() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        let app = try openApp(hands, cues: NotedCues())
        let running = begin(.steps(["key cmd+n"]))
        try await eventually("the slip is there") { self.slip(app) != nil }
        app.beginListening()
        app.abandonListening()
        XCTAssertNotNil(slip(app), "That was only a tap")
        app.beginListening()
        try await eventually("they talk, and it is gone") { self.slip(app) == nil }
        _ = await running.value
        app.abandonListening()
        await app.shutdown()
    }

    /// It says who uses the Mac, also if the voice has still something to say for the person.
    func testNoCaptionTakesItsPlace() async throws {
        let paper = WrittenVoice(), words = try XCTUnwrap(SlipText.captions(of: "It is up here.", breath: 200).first)
        paper.putUp(caption: words)
        XCTAssertEqual(paper.slip?.isCaption, true)
        paper.show(task: SlipText.task("Make a new message", for: "Claude Code"))
        try await eventually("it is there") { paper.slip?.isTask == true }
        paper.putUp(caption: words)
        paper.captionWasHeard()
        paper.takeDownCaption()
        XCTAssertEqual(paper.slip?.isTask, true)
        XCTAssertNotNil(paper.task)
        paper.show(task: nil)
        XCTAssertNil(paper.slip)
        paper.putUp(caption: words)
        XCTAssertEqual(paper.slip?.isCaption, true, "Afterwards there is room for it")
    }

    func testThePersonsOwnWordsStillGoWithTheFirstWordOfTheAnswer() {
        let paper = WrittenVoice()
        paper.show(heard: "open Notes")
        paper.answerBegins()
        XCTAssertNil(paper.slip)
    }
}
