import AppKit
import os
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp
@testable import WispCanvas

/// What hangs beside the ember while Wisp works, for somebody who writes on the line where the pointer is.
@MainActor
final class CompanionAsideTests: HandsTestCase {
    private final class NotedStage: CompanionStage {
        let frame: CGRect, model: CompanionModel
        private(set) var place = CGPoint.zero
        init(_ frame: CGRect, _ model: CompanionModel) { (self.frame, self.model) = (frame, model) }
        func show() {}
        func close() {}
        func place(at center: CGPoint, opacity: Double) { place = center }
    }

    private final class Writer: NotedHands, @unchecked Sendable {
        private let typing = OSAllocatedUnfairLock(initialState: false)
        var isWriting: Bool { get { typing.withLock { $0 } } set { typing.withLock { $0 = newValue } } }
        @MainActor override var tools: HandsTools {
            let since: @Sendable () -> Duration = { [self] in isWriting ? .milliseconds(100) : .seconds(100) }
            return HandsTools(listing: self, hands: self, settling: self, watcher: watcher, poster: self, person: Person(
                quiet: since, mouseQuiet: { .seconds(20) }, sinceInput: since, sinceTyping: since, sinceScroll: { .seconds(1_000) }, sinceSwitch: { .seconds(1_000) }, clipboard: { 0 }
            ))
        }
    }

    private let hands = Writer()
    private var stage: NotedStage?

    private func opened() throws -> AppState {
        let app = try app(hands)
        app.defaults.set(true, forKey: AppState.stopHintKey)
        let screen = NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 945)
        let overlay = Overlay(state: app, screens: { [screen] }) { frame, model in
            let stage = NotedStage(frame, model)
            self.stage = stage
            return stage
        }
        app.overlay = overlay
        overlay.show()
        return app
    }

    private var isAside: Bool { stage.map { hypot($0.place.x - CompanionMotion.aside(in: $0.frame).x, $0.place.y - CompanionMotion.aside(in: $0.frame).y) < 2 } ?? false }

    func testTheSlipOfAGuestIsNotOverTheLinesThatTheyWrite() async throws {
        let app = try opened()
        app.speaker.paper.show(task: SlipText.steps([HandStep(.wait(seconds: 1))], in: "Safari", for: "Claude Code"))
        try await eventually("the slip is there") { self.stage?.model.written != nil }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(isAside, "Nobody types")
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        hands.isWriting = false
        try await eventually("it is back beside the pointer once that is used") { !self.isAside }
        await app.shutdown()
    }

    /// A mark is something that they are to see, also while they write. The companion is the pen, wherever it waits, and goes back there.
    func testItDrawsAMarkFromTheCornerAndGoesBackThere() async throws {
        let app = try opened()
        app.speaker.paper.show(task: SlipText.steps([HandStep(.wait(seconds: 1))], in: "Safari", for: "Claude Code"))
        hands.isWriting = true
        try await eventually("it goes aside with its slip") { self.isAside && self.stage?.model.written != nil }
        let screen = try XCTUnwrap(stage).frame, rest = CGPoint(x: screen.minX + 400, y: screen.maxY - 300)
        let pen = MarkPen(legs: [MarkPen.Leg(points: [CGPoint(x: rest.x - 100, y: rest.y + 20), CGPoint(x: rest.x, y: rest.y + 20)], window: 0 ... 1)])
        XCTAssertGreaterThan(app.draw(PenJob(pen: pen, rest: rest, lean: 0, limit: 0.5)), 0)
        var hadSlip = false, wasDrawing = false
        try await eventually("it is beside its mark") {
            guard let stage = self.stage else { return false }
            if hypot(stage.place.x - rest.x, stage.place.y - rest.y) < 2 { return true }
            if stage.model.isPointing { (wasDrawing, hadSlip) = (true, hadSlip || stage.model.written != nil) }
            return false
        }
        XCTAssertFalse(hadSlip, "A slip would swing along with the pen")
        XCTAssertTrue(wasDrawing, "or it would seem to think while it draws")
        try await eventually("and the slip with it") { self.stage?.model.written?.slip.isTask == true }
        app.overlay?.returnHome()
        try await eventually("it waits in the corner again, with its slip") { self.isAside && self.stage?.model.written != nil }
        app.speaker.paper.show(task: nil)
        await app.shutdown()
    }

    func testWhatATaskSaysIsThereToo() async throws {
        let app = try opened()
        app.isActing = true
        app.notice = "Go on. I wait until you pause."
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        XCTAssertEqual(stage?.model.bubble?.text, "Go on. I wait until you pause.")
        app.notice = nil
        app.isActing = false
        try await eventually("it comes back") { !self.isAside }
        await app.shutdown()
    }

    /// How it went would hang over the next lines as well. It is read in the corner, and only then the companion goes back.
    func testTheLastWordsOfATaskAreReadInTheCorner() async throws {
        let app = try opened()
        app.isActing = true
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        app.phase = .speaking
        app.isActing = false
        for _ in 1 ... 8 {
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertTrue(isAside, "It still talks")
        }
        app.notice = "I put milk on your list."
        app.phase = .idle
        for _ in 1 ... 20 {
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(isAside, "They are still reading")
        }
        try await eventually("it was read", within: 10) { self.stage?.model.bubble == nil }
        try await eventually("it goes back") { !self.isAside }
        await app.shutdown()
    }

    /// That an app is somewhere behind is not said, and only comes after the voice. It would hang over the next lines as well.
    func testWhereItIsIsReadInTheCornerToo() async throws {
        let app = try opened(), place = "Mail is behind your window."
        app.isActing = true
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        app.phase = .speaking
        app.isActing = false
        app.showEnd("I put milk on your list.", after: "", at: place)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(stage?.model.bubble, "It is still being said")
        app.phase = .idle
        app.endWasHeard()
        for _ in 1 ... 20 {
            XCTAssertEqual(stage?.model.bubble?.text, place)
            XCTAssertTrue(isAside)
            try await Task.sleep(for: .milliseconds(100))
        }
        try await eventually("it goes back once that was read", within: 5) { !self.isAside }
        XCTAssertNil(stage?.model.bubble)
        await app.shutdown()
    }

    /// Whoever moves the mouse looks at it, and whoever asks the next thing wants the answer to that beside the pointer.
    func testItComesBackAtOnceForTheMouseAndForANewQuestion() async throws {
        for hasAsked in [true, false] {
            hands.isWriting = false
            let app = try opened()
            app.isActing = true
            hands.isWriting = true
            try await eventually("it goes aside") { self.isAside }
            app.isActing = false
            app.notice = "I put milk and eggs and everything else on your list, and it is quite long by now."
            if hasAsked { app.phase = .thinking } else { hands.isWriting = false }
            try await eventually("it comes back", within: 1.5) { !self.isAside }
            hands.isWriting = true
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertFalse(isAside, "And it stays there")
            app.phase = .idle
            await app.shutdown()
        }
    }

    // MARK: - Boards

    func testItKeepsOffTheBoardsInItsCorner() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 945), corner = CompanionMotion.aside(in: screen)
        func aside(_ papers: CGRect...) -> CGPoint { CompanionMotion.aside(in: screen, clearOf: papers) }
        XCTAssertEqual(aside(CGRect(x: 24, y: 500, width: 600, height: 400)), corner)
        let right = CGRect(x: 900, y: 24, width: 588, height: 420), left = CGRect(x: 24, y: 24, width: 500, height: 420)
        XCTAssertEqual(aside(right), CGPoint(x: screen.maxX - corner.x, y: corner.y), "The other corner is free")
        let above = aside(right, left)
        XCTAssertEqual(above.x, corner.x)
        XCTAssertFalse(CompanionMotion.room(at: above, in: screen).intersects(right))
        XCTAssertEqual(aside(screen), corner, "There is no room anywhere")
    }

    /// The boards that are open count when it goes aside, and it stays there when they are closed.
    func testItWaitsInTheOtherCornerIfABoardIsThere() async throws {
        let app = try opened()
        answer("@board flow \"Login\"\n@node a \"You sign in\" start\nIt goes like this.")
        try await ask(app, "How does it work?")
        let screen = try XCTUnwrap(stage).frame, corner = CompanionMotion.aside(in: screen), board = try XCTUnwrap(app.drawings.boards.first)
        app.drawings.move(board.id, to: CGPoint(x: screen.maxX - board.frame.width - 24, y: screen.minY + 24))
        hands.isWriting = true
        app.isActing = true
        let place = CGPoint(x: screen.minX + screen.maxX - corner.x, y: corner.y)
        func isThere() -> Bool { stage.map { hypot($0.place.x - place.x, $0.place.y - place.y) < 2 } ?? false }
        try await eventually("it is in the other corner") { isThere() }
        app.drawings.close(board.id)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(isThere(), "It does not move about")
        app.isActing = false
        await app.shutdown()
    }

    /// It has found its place when it went aside. What opens later goes somewhere else.
    func testABoardThatOpensMeanwhileLeavesItsPlaceAlone() async throws {
        let app = try opened()
        app.isActing = true
        XCTAssertNil(app.drawings.waitingPlace())
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        let place = try XCTUnwrap(app.drawings.waitingPlace()), size = CGSize(width: 560, height: 420)
        XCTAssertTrue(app.drawings.placement(for: nil).keepClear.contains(place))
        let displays = [Display(frame: try XCTUnwrap(stage).frame, visibleFrame: try XCTUnwrap(stage).frame)]
        XCTAssertFalse(try XCTUnwrap(BoardPlacement(displays: displays, keepClear: [place]).opening(for: size, upTo: size)).intersects(place))
        app.isActing = false
        hands.isWriting = false
        try await eventually("it is back") { !self.isAside }
        XCTAssertNil(app.drawings.waitingPlace())
        await app.shutdown()
    }

    /// They write, and hold the keys in between. Whatever Wisp does for them then, their hands are still at the text.
    func testItStaysInTheCornerWhileTheyTalkToIt() async throws {
        let app = try opened(), task = Task<Void, Never> { try? await Task.sleep(for: .seconds(30)) }
        defer { task.cancel() }
        (app.phase, app.draft, app.replyTask) = (.thinking, ReplyDraft(question: "Write it down"), task)
        app.isActing = true
        hands.isWriting = true
        try await eventually("it goes aside") { self.isAside }
        app.beginListening()
        for _ in 1 ... 10 {
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertTrue(isAside)
        }
        XCTAssertNotNil(app.paused)
        app.abandonListening()
        app.tellBeside("Volume 40%")
        XCTAssertTrue(isAside)
        XCTAssertEqual(stage?.model.bubble?.text, "Volume 40%")
        app.isActing = false
        await app.shutdown()
    }

    /// The companion may have drawn or pointed at something meanwhile, and Wisp still waits.
    func testOnceItIsBackASmallSignIsLeftOfWhatItWaitsFor() async throws {
        let app = try opened()
        app.isActing = true
        app.waits(for: .hands)
        XCTAssertEqual(stage?.model.bubble?.text, "I need your mouse and keyboard for a second.")
        app.overlay?.returnHome()
        XCTAssertEqual(stage?.model.bubble?.text, CompanionNote.sign)
        app.waits(for: nil)
        XCTAssertNil(stage?.model.bubble)
        app.isActing = false
        await app.shutdown()
    }

    /// An answer is read where the pointer is, also by somebody who has typed the question.
    func testAnAnswerStaysBesideThePointer() async throws {
        let app = try opened()
        hands.isWriting = true
        app.notice = "Copied."
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(isAside)
        await app.shutdown()
    }

    /// Beside an answer the companion sets out to the next mark after a moment, and nobody had read why the volume stayed as it was.
    func testWhyItDidNotWorkComesAlongToTheNextMark() async throws {
        for (words, stays) in [(InstantHands.withoutVolume, true), ("Volume 40%", false)] {
            let app = try opened()
            app.phase = .speaking
            app.notice = words
            XCTAssertEqual(stage?.model.bubble?.text, words)
            app.overlay?.fly(to: CGPoint(x: 300, y: 300), label: "Share", within: .infinity)
            XCTAssertEqual(stage?.model.bubble?.text, stays ? words : nil)
            app.phase = .idle
            await app.shutdown()
        }
    }

    /// As with "Waiting": once it could be read, a small sign is enough.
    func testTheSlipOfAGuestGetsSmall() async throws {
        let paper = WrittenVoice()
        let steps = try XCTUnwrap(SlipText.steps([HandStep(.wait(seconds: 1))], in: "Safari", for: "Claude Code")), waits = try XCTUnwrap(SlipText.waiting(for: .hands, "Claude Code"))
        paper.show(task: steps)
        try await eventually("it is there") { paper.slip?.text == steps }
        try await eventually("it is small", within: 10) { paper.slip?.text.lines == ["Claude Code"] }
        XCTAssertEqual(paper.slip?.isTask, true)
        XCTAssertEqual(paper.task, steps)
        paper.show(task: waits)
        try await eventually("this wants something") { paper.slip?.text == waits }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(paper.slip?.text, waits)
        paper.show(task: nil)
        XCTAssertNil(paper.slip)
        paper.show(task: waits)
        try await eventually("also as the first one") { paper.slip?.text == waits }
        paper.show(task: nil)
    }
}
