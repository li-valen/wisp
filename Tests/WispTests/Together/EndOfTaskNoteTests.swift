import Combine
import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What hangs beside the companion when a task is done, with the real `Overlay` on a screen that nobody sees.
@MainActor
final class EndOfTaskNoteTests: TogetherTestCase {
    private final class NotedStage: CompanionStage {
        let frame: CGRect, model: CompanionModel
        init(_ frame: CGRect, _ model: CompanionModel) { (self.frame, self.model) = (frame, model) }
        func show() {}
        func close() {}
        func place(at center: CGPoint, opacity: Double) {}
    }

    private static let end = "I put milk on your list.", place = "Mail is behind your window."
    private static let marked = "@circle 100 100 80 40 \"Share\"\nThe button for that is up here.\n@circle 600 500 80 40 \"Export\"\nAnd this one brings it back.\n"
    private var stage: NotedStage?, overlay: Overlay?
    private var watching: Set<AnyCancellable> = []

    private func opened(_ length: Double) async throws -> AppState {
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        voice = patient(length)
        let hands = MailBehind()
        let app = try await wisp(hands), screen = try XCTUnwrap(NSScreen.screens.first?.frame)
        let overlay = Overlay(state: app, screens: { [screen] }) { [unowned self] in
            let made = NotedStage($0, $1)
            stage = made
            return made
        }
        (app.overlay, self.overlay) = (overlay, overlay)
        // As when an app was opened for them and stays behind.
        hands.slows = { [weak app] _ in
            Task { @MainActor in app?.isOutOfSight("Mail", .behind) }
            return .milliseconds(200)
        }
        overlay.show()
        return app
    }

    private var bubble: String? { stage?.model.bubble.flatMap { $0.tint == nil ? $0.text : nil } }

    func testTheLastSentenceHangsThereOnce() async throws {
        for isMutedNow in [false, true] {
            StubAPI.reset()
            isMuted.withLock { $0 = isMutedNow }
            let app = try await opened(1)
            app.defaults.set(true, forKey: Switch.captions.rawValue)
            var both: [String] = []
            let model = try XCTUnwrap(stage?.model)
            model.$bubble.combineLatest(model.$written).sink { bubble, written in
                if let bubble, let slip = written?.slip, !slip.isQuestion, bubble.text.contains(slip.text.words) { both += [bubble.text] }
            }.store(in: &watching)
            StubAPI.script([["Sure, one moment.\n@do type \"Milk\"\n@do done \"\(Self.end)\"".replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")]])
            app.ask("Put milk on my list")
            try await eventually("it says where that is") { self.bubble?.contains(Self.place) == true }
            XCTAssertEqual(bubble, Self.place, "The rest stands on the slip, muted: \(isMutedNow)")
            XCTAssertEqual(app.notice, Self.end + " " + Self.place, "The panel has all of it")
            XCTAssertEqual(both, [], "muted: \(isMutedNow)")
            try await finish(app)
            await app.shutdown()
        }
    }

    /// Claude is done with the task long before anybody has heard of the second button.
    func testItComesAfterAllThatIsSaidAndStaysLongEnoughToRead() async throws {
        let app = try await opened(1.2)
        answer(Self.marked + "@do type \"Milk\"\n@do done \"\(Self.end)\"")
        app.ask("Where are both buttons? And put milk on my list")
        var shownFor = 0.0, last = Date.now
        try await eventually("it hangs there", within: 20) { self.bubble?.contains(Self.place) == true }
        XCTAssertEqual(bubble, Self.place, "They have just heard the rest, and it would lie on what is marked")
        XCTAssertEqual(heard.all.count, 3)
        XCTAssertFalse(app.speaker.isSpeaking, "after its last sentence")
        XCTAssertNotNil(app.notice)
        try await eventually("and goes again", within: 12) {
            if self.bubble?.contains(Self.place) == true { shownFor += Date.now.timeIntervalSince(last) }
            last = .now
            return self.bubble == nil
        }
        XCTAssertGreaterThan(shownFor, 2.8)
        await app.shutdown()
    }

    /// "Okay, I am saving it", and that takes a while. Nothing else says that it is done.
    func testWhatWasSaidLongAgoHangsThereAtTheEnd() async throws {
        let app = try await opened(0.3)
        StubAPI.script([["Okay, I am saving it.\n@do key cmd+s\n@do wait 2\n".replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")], []])
        app.ask("Save this for me")
        try await eventually("it is done", within: 15) { app.notice?.hasPrefix("Okay, I am saving it.") == true }
        try await eventually("it hangs there") { self.bubble?.hasPrefix("Okay, I am saving it.") == true }
        await app.shutdown()
    }

    /// Claude ends a task without `done` as well. Its last words are only now said then, and nobody has to read them after that. With a board no caption has them.
    func testWhatIsOnlyNowSaidDoesNotHangThereAgain() async throws {
        let app = try await opened(0.6), last = "Tomorrow it opens again at ten."
        StubAPI.script([["One moment.\n@do key cmd+n\n".replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")], ["@board flow \"Library\"\n@node a \"Open\" start\n@node b \"Closed\"\n@edge a b\nThe library closes at nine tonight.\n" + last]])
        app.ask("Look up when the library closes")
        try await eventually("it says where that is", within: 15) { self.bubble?.contains(Self.place) == true }
        XCTAssertEqual(bubble, Self.place)
        XCTAssertEqual(heard.all.last, last)
        XCTAssertEqual(app.notice, last + " " + Self.place)
        await app.shutdown()
    }

    /// The panel closes once the first step is done, and whoever opens it again finds how it went.
    func testThePanelHasItAtOnce() async throws {
        let app = try await opened(1.5)
        answer(Self.marked + "@do type \"Milk\"\n@do done \"\(Self.end)\"")
        app.ask("Where are both buttons? And put milk on my list")
        try await eventually("it is done") { app.notice?.contains(Self.end) == true }
        XCTAssertTrue(app.speaker.isSpeaking)
        XCTAssertNil(bubble)
        app.cancel()
        await app.shutdown()
    }
}
