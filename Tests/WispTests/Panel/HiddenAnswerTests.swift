import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Answers and tasks while the companion is hidden: what it would have shown or carried beside it has to come in another way.
@MainActor
final class HiddenAnswerTests: HandsTestCase {
    private static let export = "Where do I export this?"

    private let companion = NotedCompanion()

    private func hidden(_ hands: NotedHands = NotedHands()) throws -> AppState {
        let app = try app(hands)
        (app.overlay, app.isHidden) = (companion, true)
        return app
    }

    /// The labels of everything that is marked, and where each mark is on the desktop.
    private func marks(_ app: AppState) -> [(label: String, place: CGRect)] {
        (app.drawings.screens + [app.drawings.outline].compactMap { $0 }).flatMap { screen in
            screen.marks.compactMap { mark in
                guard let (label, _) = mark.shown, let area = screen.area(of: mark) else { return nil }
                return (label, area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom))
            }
        }
    }

    // MARK: - Places

    /// "@point" is the usual way to show where something is, and the only one with drawing off. Nothing flies there now.
    func testAPlaceIsMarkedWhereTheCompanionWouldBe() async throws {
        for isDrawing in [true, false] {
            let app = try hidden(), before = places.count
            app.defaults.set(isDrawing, forKey: Switch.drawings.rawValue)
            answer("@point 1312 64 \"Share\"\nIt's up here, in the toolbar.\n")
            try await ask(app, Self.export)
            let mark = try XCTUnwrap(marks(app).first, "drawing: \(isDrawing)")
            XCTAssertEqual(marks(app).count, 1)
            XCTAssertEqual(mark.label, "Share")
            XCTAssertEqual(mark.place.midX, 1239.84, accuracy: 1)
            XCTAssertEqual(mark.place.midY, 921.5, accuracy: 1)
            XCTAssertEqual(places.count, before + 1, "The panel makes way for it, once")
            StubAPI.reset()
            await app.shutdown()
        }
    }

    /// Under the label of a companion that nobody sees it would say "Do it for me" about nothing.
    func testTheSlipHangsBesideTheMark() async throws {
        let app = try hidden()
        answer("@point 1312 64 \"Share\"\nIt's up here, in the toolbar.\n")
        try await ask(app, Self.export)
        let slip = try XCTUnwrap(app.drawings.handover.slip), mark = try XCTUnwrap(marks(app).first).place
        XCTAssertFalse(slip.intersects(CGRect(center: mark, size: CGSize(width: 90, height: 30))), "It covers what it is about")
        let way = CGSize(width: abs(slip.midX - mark.midX), height: abs(slip.midY - mark.midY))
        XCTAssertLessThan(min(way.width, way.height), 1, "\(slip) is askew to \(mark), as under the label of the companion")
        XCTAssertLessThan(max(way.width, way.height), 150)
        await app.shutdown()
    }

    /// As large as the control is, if the list of the front window has it. A page is no control, and neither is nothing.
    func testAControlGetsARing() throws {
        let share = CGRect(x: 1180, y: 892, width: 84, height: 28)
        for (control, isRing) in [(share, true), (TwoDisplays.laptop.frame, false), (nil, false)] as [(CGRect?, Bool)] {
            let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
            drawings.marksPlaces = true
            drawings.keeper.fit = { MarkFit(controls: [control].compactMap { $0 }, window: nil) }
            _ = drawings.begin(question: Self.export, on: TwoDisplays.pictures(), isDrawing: false)
            _ = drawings.words(in: "@point 1293 80 \"Share\"\n")
            let screen = try XCTUnwrap(drawings.screens.first), mark = try XCTUnwrap(screen.marks.first)
            guard isRing else {
                guard case .point = mark else { return XCTFail("\(mark)") }
                continue
            }
            guard case .circle = mark, let area = screen.area(of: mark) else { return XCTFail("\(mark)") }
            let place = area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom)
            for (side, wanted) in [(place.minX, share.minX), (place.maxX, share.maxX), (place.minY, share.minY), (place.maxY, share.maxY)] {
                XCTAssertEqual(side, wanted, accuracy: 0.1)
            }
        }
    }

    /// Its screen was unplugged meanwhile, or never was there.
    func testNothingIsMarkedOnAScreenThatIsGone() {
        var displays = TwoDisplays.all
        let drawings = Drawings(displays: { displays }, pointer: { .zero })
        drawings.marksPlaces = true
        _ = drawings.begin(question: Self.export, on: TwoDisplays.pictures(), isDrawing: true)
        displays = [TwoDisplays.laptop]
        _ = drawings.words(in: "@point 100 80 \"There\" s2\n@point 100 80 \"Nowhere\" s3\n")
        XCTAssertFalse(drawings.screens.hasMarks)
    }

    func testWhileItIsThereItFliesAndMarksNothing() async throws {
        let app = try app(NotedHands())
        app.overlay = companion
        answer("@point 1312 64 \"Share\"\nIt's up here.\n")
        try await ask(app, Self.export)
        XCTAssertEqual(companion.calls, ["fly to Share"])
        XCTAssertEqual(marks(app).count, 0)
        XCTAssertEqual(places.count, 1)
        await app.shutdown()
    }

    /// Claude is not told to write this, and sometimes does.
    func testAPlaceInATagIsMarkedToo() async throws {
        let app = try hidden()
        answer("It is up there. [POINT:1312,64:Share]")
        try await ask(app, Self.export)
        XCTAssertEqual(marks(app).map(\.label), ["Share"])
        await app.shutdown()
    }

    /// "Bring back the mail board", and it was there all the time.
    func testABoardThatIsOpenAlreadyIsPointedOut() async throws {
        let app = try hidden()
        answer("@board flow \"Mail\"\n@node a \"Write\" start\n@node b \"Send\" result\n@edge a b\nLike this.\n")
        try await ask(app, "How does mail work?")
        let board = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(marks(app).count, 0)
        app.ask("Bring back the mail board")
        XCTAssertEqual(marks(app).map(\.label), ["Here it is"])
        XCTAssertTrue(try XCTUnwrap(marks(app).first).place.insetBy(dx: -2, dy: -2).intersects(board.frame))
        XCTAssertEqual(app.drawings.boards.map(\.frame), [board.frame], "It stays where the person is used to seeing it")
        XCTAssertEqual(companion.calls, ["hide"])
        app.isHidden = false
        app.ask("Bring back the mail board")
        XCTAssertEqual(companion.calls.last, "visit Here it is")
        XCTAssertEqual(marks(app).count, 0, "Now it goes there itself")
        await app.shutdown()
    }

    /// The marks of an answer keep their places and their numbers, and the frame goes again by itself.
    func testTheFrameAroundABoardIsNoMarkOfTheAnswer() async throws {
        let clock = ManualClock()
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        drawings.clock = clock
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"Mail\"\n@node a \"Write\" start\n@node b \"Send\"\n@edge a b\n@circle 1200 700 80 40 \"Here\"\n")
        let board = try XCTUnwrap(drawings.boards.first)
        drawings.pointOut(board, "Here it is")
        _ = drawings.words(in: "@circle 1206 706 70 30 \"And here\"\n")
        XCTAssertEqual(drawings.boards.map(\.frame), [board.frame], "It does not run away from its own frame")
        XCTAssertEqual(drawings.outline?.marks.count, 1)
        guard let outline = drawings.outline, case let .box(around, _, _)? = outline.marks.first else { return XCTFail("There is no frame") }
        let sheet = CGRect(x: outline.displayFrame.minX + around.minX, y: outline.displayFrame.maxY - around.maxY, width: around.width, height: around.height)
        XCTAssertEqual(sheet.size, board.paper, "Around the paper, and the buttons are above it")
        XCTAssertEqual(CGPoint(x: sheet.maxX, y: sheet.minY), CGPoint(x: board.frame.maxX, y: board.frame.minY))
        XCTAssertEqual(drawings.screens.flatMap(\.marks).count, 2)
        try await eventually("it waits") { clock.sleeping == 1 }
        clock.advance(by: .seconds(5))
        try await eventually("the frame has gone") { drawings.outline == nil }
        XCTAssertEqual(drawings.screens.first?.marks.count, 2)
    }

    // MARK: - Tasks

    private func startTyping(_ app: AppState) async throws {
        answer("@do key a\n@do key b\n@do done \"Typed.\"")
        app.ask("Type a and b")
        try await eventually("it acts") { app.isActing }
    }

    /// The panel is closed during a task, and the slip with the reason would be beside the companion.
    func testWhyATaskStoppedIsSaidAloud() async throws {
        let hands = NotedHands(commandTime: .milliseconds(400))
        let app = try hidden(hands)
        try await startTyping(app)
        hands.watcher.onStop?(.escape)
        try await eventually("it stopped") { app.phase == .idle && !app.isActing }
        XCTAssertEqual(heard.all.count, 1)
        XCTAssertTrue(try XCTUnwrap(heard.all.first).hasPrefix("Stopped."), "\(heard.all)")
        XCTAssertEqual(app.notice, heard.all.first)
        await app.shutdown()
    }

    func testAShortcutThatStoppedATaskIsSaidAloudToo() async throws {
        let app = try hidden(NotedHands(commandTime: .milliseconds(400)))
        try await startTyping(app)
        app.beginListening()
        app.abandonListening()  // another app's shortcut
        XCTAssertTrue(heard.all.last?.hasPrefix("Stopped.") ?? false, "\(heard.all)")
        XCTAssertEqual(app.notice, heard.all.last)
        await app.shutdown()
    }

    func testWhoSeesTheReasonDoesNotHearIt() async throws {
        let hands = NotedHands(commandTime: .milliseconds(400))
        let app = try app(hands)
        try await startTyping(app)
        hands.watcher.onStop?(.escape)
        try await eventually("it stopped") { app.phase == .idle && !app.isActing }
        XCTAssertNotNil(app.notice)
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// It is shown once ever, beside the companion.
    func testHowToStopWaitsForATaskThatCanBeSeen() async throws {
        let app = try hidden(NotedHands(commandTime: .milliseconds(100)))
        var notices: [String] = []
        let watch = app.$notice.sink { if let words = $0 { notices += [words] } }
        defer { watch.cancel() }
        answer("@do key a\n@do done \"Typed.\"", "@do key b\n@do done \"Typed again.\"")
        try await ask(app, "Type")
        XCTAssertEqual(notices, ["Typed."])
        app.isHidden = false
        try await ask(app, "Type again")
        XCTAssertEqual(notices, ["Typed.", "Press Esc twice to stop me.", "Typed again."])
        await app.shutdown()
    }

    // MARK: - The voice and the microphone

    /// Nothing else is spoken while the phase says that something failed. Wisp must not hear itself say it.
    func testAFailureIsNotReadIntoTheMicrophone() async throws {
        let app = try hidden()
        app.fail("The connection was lost.")
        app.beginListening()
        app.speaker.enqueue("More of it.")
        XCTAssertEqual(heard.all, ["The connection was lost."], "It has paused")
        app.abandonListening()
        XCTAssertEqual(heard.all, ["The connection was lost.", "More of it."], "It was a shortcut of another app, so the rest comes")
        XCTAssertEqual(app.phase, .failed("The connection was lost."))
        await app.shutdown()
    }
}

/// "Get out of the way" with something else of Wisp's in the way.
@MainActor
final class InTheWayTests: HandsTestCase {
    private static let board = "@board flow \"Mail\"\n@node a \"Write\" start\n@node b \"Send\" result\n@edge a b\nLike this.\n"

    func testABoardIsWhatHasToGo() async throws {
        for words in ["Get out of the way", "Go away", "Disappear"] {
            let app = try app(NotedHands())
            answer(Self.board, "@clear\nGone.\n")
            try await ask(app, "How does mail work?")
            try await ask(app, words)
            XCTAssertFalse(app.isHidden, words)
            XCTAssertEqual(app.drawings.boards.count, 0, words)
            XCTAssertEqual(StubAPI.questions.count, 2, words)
            StubAPI.reset()
            await app.shutdown()
        }
    }

    func testWithItsNameTheCompanionGoesAndTheBoardStays() async throws {
        for words in ["Hide yourself", "Go away, Wisp", "Hide Wisp", "Make yourself invisible"] {
            let app = try app(NotedHands())
            answer(Self.board)
            try await ask(app, "How does mail work?")
            app.ask(words)
            XCTAssertTrue(app.isHidden, words)
            XCTAssertEqual(app.drawings.boards.count, 1, words)
            XCTAssertEqual(StubAPI.questions.count, 1, words)
            StubAPI.reset()
            await app.shutdown()
        }
    }

    /// Asking takes the marks away already, so by then nothing can be seen of them.
    func testAMarkIsWhatHasToGo() async throws {
        let app = try app(NotedHands(), hearing: SpokenScript(timedWords: [.init("Go", 60...180), .init("away", 190...400)]))
        answer("@circle 100 100 80 40 \"Here\"\nHere.\n", "Okay.")
        try await ask(app, "Where is it?")
        XCTAssertTrue(app.drawings.screens.hasMarks)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await finish(app)
        XCTAssertFalse(app.isHidden)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testWithNothingElseThereItIsTheCompanion() async throws {
        let app = try app(NotedHands())
        app.ask("Go away")
        XCTAssertTrue(app.isHidden)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// The name can come last, and until then nobody knows.
    func testItIsNotAskedEarly() async throws {
        let app = try app(NotedHands())
        answer(Self.board)
        try await ask(app, "How does mail work?")
        XCTAssertTrue(app.mayAnswerItself("go away"))
        XCTAssertFalse(app.mayAnswerItself("go away from this page"))
        await app.shutdown()
    }
}
