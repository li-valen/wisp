import WispCanvas
import WispCore
import WispDoor
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// What Claude Code has shown to the person. Nobody hears a word of that answer, so nothing on the screens may wait for one.
@MainActor
final class GuestDrawingTests: DoorTogetherCase {
    private static let share = "@circle 100 100 80 40 \"Share\"\n", export = "@circle 600 500 80 40 \"Export\"\n"
    private static let flow = "@board flow \"Login\"\n@node a \"You sign in\" start\n@node b \"The server looks you up\"\n@edge a b\n"
    private static let slope = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
        + "Take two points on the curve.\n@move run h 1.5 slow\nNow one slides into the other.\nAnd that is the slope there.\n"
    private let card = SeenCard()

    private func moving() async throws -> AppState {
        let app = try await open()
        app.drawings.motion.reducesMotion = { false }
        return app
    }

    private func player(_ app: AppState, _ title: String) async throws -> StagePlayer {
        let board = try XCTUnwrap(app.drawings.boards.last { $0.board.title == title })
        let player = try XCTUnwrap(app.drawings.motion.player(for: board.id))
        player.attach(card)
        return player
    }

    // MARK: - Marks

    /// A lot of words come before the second one, and the answer still goes on when both are there.
    func testMarksWaitForNoWordsAndTheCompanionDrawsEachOfThem() async throws {
        let app = try await open()
        (StubAPI.answer, StubAPI.pace) = (["There are two of them. ", Self.share, "It is up here on the right. ", "\n" + Self.export, "This one is new. "] + Array(repeating: "And so on. ", count: 60), 0.1)
        let running = begin(.ask("Show them both buttons"))
        try await eventually("both are there", within: 8) { self.marks(app) == ["Share", "Export"] }
        XCTAssertNotNil(app.draft, "It still arrives")
        XCTAssertEqual(companion.drawn, 2)
        XCTAssertEqual(heard.all, [])
        app.cancel()
        _ = await running.value
        await app.shutdown()
    }

    /// With the voice each makes room for the next, because the words say which one is meant. Here nobody says that.
    func testAllOfThemStayWithTheirNames() async throws {
        let app = try await open()
        answer(Self.share + "It is up here on the right.\n" + Self.export + "Then you choose this one.")
        try await guest(app, "Show them both buttons")
        XCTAssertEqual(marks(app), ["Share", "Export"])
        let cues = app.drawings.screens.flatMap(\.cues)
        XCTAssertEqual(cues.map(\.hasLabel), [true, true], "\(cues)")
        XCTAssertEqual(cues.map(\.stays), [true, true], "so the label of one keeps off the other")
        await app.shutdown()
    }

    /// Whoever has asked can go on with the answer while the companion is still on its way.
    func testTheAnswerDoesNotWaitForTheCompanion() async throws {
        let app = try await open()
        companion.flight = 1.5
        answer(Self.share + "It is up here.")
        let end = await call(.ask("Show them the button"))
        XCTAssertEqual(end.text, "It is up here.")
        XCTAssertEqual(marks(app), [])
        try await eventually("it is there") { self.marks(app) == ["Share"] }
        try await eventually("the guest has gone") { app.door.guest == nil }
        XCTAssertEqual(marks(app), ["Share"], "It stays for the person")
        await app.shutdown()
    }

    /// The next question of the same guest, while the marks for the one before are still being drawn.
    func testWhatWasNotDrawnYetGoesWithItsAnswer() async throws {
        let app = try await open()
        companion.flight = 0.8
        answer(Self.share + Self.export + "Two of them.", "Nothing to see here.")
        let first = await call(.ask("Show them both buttons"))
        XCTAssertFalse(first.hasFailed, first.text)
        let second = try await guest(app, "What is on the screen?")
        XCTAssertEqual(second.text, "Nothing to see here.")
        let drawn = companion.drawn
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertEqual(companion.drawn, drawn, "Nobody goes on with the marks of an answer that is over")
        XCTAssertFalse(app.drawings.screens.contains { !$0.waiting.isEmpty })
        await app.shutdown()
    }

    /// The door is closed while the companion is on its way, and nothing else stops it.
    func testNothingIsLeftOfTheGuestsMarksOnceTheyHaveGone() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        drawings.voice = { 0 }
        drawings.onDraw = { _ in 1 }
        drawings.guestComes(Handover())
        _ = drawings.begin(question: "Show them both", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: Self.share + "It is up here.\n" + Self.export + "And this one.\n") + drawings.finish()
        XCTAssertFalse(drawings.screens.flatMap(\.waiting).isEmpty)
        drawings.guestGoes()
        XCTAssertFalse(drawings.screens.hasMarks, "Nobody has seen either")
    }

    func testWhileTheCompanionIsHiddenTheyComeWithoutIt() async throws {
        let app = try await open()
        app.isHidden = true
        answer("@point 100 100 \"Share\"\nIt is up here.\n" + Self.export + "Then you choose this one.")
        try await guest(app, "Show them both buttons")
        XCTAssertEqual(marks(app), ["Share", "Export"])
        XCTAssertEqual(companion.calls, ["hide"])
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    /// Marks for the person are gone with the first one for the guest, which is then looked up in a picture of its own.
    func testTheirFirstMarkGoesByItsOwnPicture() async throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        drawings.voice = { 0 }
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: true)
        _ = drawings.words(in: "@underline 100 100 200 \"gap\"\nZero is left out.\n") + drawings.finish()
        drawings.tellTheRest()
        drawings.guestComes(Handover())
        let page = ScreenImage(jpeg: Data([1]), label: "Screen", size: TwoDisplays.pictures()[0].image.size)
        let pictures = TwoDisplays.pictures().map { CapturedScreen(image: page, displayFrame: $0.displayFrame, hasCursor: false) }
        _ = drawings.begin(question: "Show them the button", on: pictures, isDrawing: true)
        try await eventually("it was looked at, while the marks of the person were still there") { drawings.answer.reading.unseen.isEmpty }
        XCTAssertTrue(drawings.hasLastingMarks)
        _ = drawings.words(in: Self.share)
        XCTAssertFalse(drawings.answer.reading.unseen.isEmpty, "Labels keep off what there is to read")
        XCTAssertEqual(drawings.screens.flatMap(\.marks).count, 1)
    }

    /// "Clear everything" is about what the guest has had drawn.
    func testClearingTakesNoMarkOfThePersons() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        drawings.voice = { 0 }
        _ = drawings.begin(question: "Check my proof", on: TwoDisplays.pictures(), isDrawing: true, marksStay: true)
        _ = drawings.words(in: "@underline 100 100 200 \"gap\"\nZero is left out.\n") + drawings.finish()
        drawings.tellTheRest()
        drawings.guestComes(Handover())
        _ = drawings.begin(question: "Clear it", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@clear\nGone.\n") + drawings.finish()
        XCTAssertTrue(drawings.hasLastingMarks)
        drawings.guestGoes()
        XCTAssertTrue(drawings.hasLastingMarks)
    }

    // MARK: - Boards

    /// Nobody talks along, so it opens once, with all of it, and nothing on it moves for a line that comes later.
    func testABoardOpensOnceWithAllOfIt() async throws {
        let app = try await open()
        let lines = Self.flow.split(separator: "\n").map { $0 + "\n" }
        (StubAPI.answer, StubAPI.pace) = (["First you sign in. "] + lines.map(String.init) + ["That is all."], 0.15)
        var seen: [CGRect] = [], nodes: Set<Int> = []
        let watch = app.drawings.$boards.sink { boards in
            guard let board = boards.first else { return }
            if seen.last != board.frame { seen += [board.frame] }
            nodes.insert(board.board.ink.nodes.count)
            XCTAssertNil(board.seen, "All of it can be seen")
        }
        defer { watch.cancel() }
        try await guest(app, "Draw the login")
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertEqual(seen.count, 1, "\(seen)")
        XCTAssertEqual(nodes, [2])
        await app.shutdown()
    }

    /// The person's own fills with the voice. As long as it does, nobody else gets a turn, and afterwards all of it stays there.
    func testThePersonsBoardIsWholeBeforeAGuestComesAndStaysSo() async throws {
        voice = patient(0.7)
        let app = try await open()
        answer(Self.flow.replacingOccurrences(of: "@node b", with: "First you sign in with your name.\n@node b") + "Then the server looks you up.", "@clear\n" + Self.flow + "There.")
        app.ask("Draw the login")
        try await eventually("a part of it can be seen") { app.drawings.boards.first?.seen != nil }
        let early = await call(.ask("Draw it, too"))
        XCTAssertTrue(early.hasFailed, early.text)
        try await finish(app)
        let board = app.drawings.boards.first
        XCTAssertNil(board?.seen)
        try await guest(app, "Draw it, too")
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(app.drawings.boards.first, board, "as it was, before and after the guest")
        await app.shutdown()
    }

    /// Its steps wait for words that nobody says.
    func testABoardThatMovesPlaysByItself() async throws {
        let app = try await moving()
        answer(Self.slope)
        let running = begin(.ask("Show them what a slope is"))
        try await eventually("the board is there") { app.drawings.boards.last?.board.stage != nil }
        let player = try await player(app, "Closing in")
        try await eventually("it moves") { player.show.isRunning }
        try await eventually("and comes to its end", within: 12) { !player.isOpen }
        XCTAssertNil(player.leftAt)
        _ = await running.value
        await app.shutdown()
    }

    /// A board of the person's goes on, whatever a guest asks for, and is not wound back to words that were said long ago.
    func testThePersonsBoardGoesOnBesideAGuest() async throws {
        let app = try await moving()
        answer(Self.slope, "Nothing to see here.", Self.flow + "There.")
        try await ask(app, "What is a slope?")
        let player = try await player(app, "Closing in")
        player.replay()
        XCTAssertTrue(player.show.isRunning)
        try await guest(app, "What is on the screen?")
        XCTAssertTrue(player.show.isRunning, "Nobody has asked for anything else")
        XCTAssertEqual(app.drawings.motion.voice, .end)
        XCTAssertNotNil(app.drawings.shownMotion, "\"Again\" is still about it")
        try await guest(app, "Draw the login")
        XCTAssertTrue(player.show.isRunning)
        app.beginListening()
        try await eventually("their own question ends it, as ever") { !player.isOpen }
        app.cancel()
        await app.shutdown()
    }

    /// Claude Code stops what it has asked for, or its answer fails. The person's board goes on, or stays where they have paused it to think.
    func testThePersonsBoardStaysAsItIsWhenAGuestStopsOrFails() async throws {
        for (isPaused, fails) in [(false, false), (true, false), (false, true), (true, true)] {
            StubAPI.reset()
            let app = try await moving(), what = "paused \(isPaused), fails \(fails)"
            StubAPI.script([[Self.slope]])
            try await ask(app, "What is a slope?")
            let player = try await player(app, "Closing in")
            player.replay()
            if isPaused { player.pause() }
            let steps = Task<Void, Never> { try? await Task.sleep(for: .seconds(30)) }
            app.stepsTask = steps
            (StubAPI.answer, StubAPI.pace, StubAPI.stop) = fails ? ([], 0, nil) : (Array(repeating: "And so on. ", count: 60), 0.1, StubAPI.stop)
            let running = begin(.ask("What is on the screen?"))
            if !fails {
                try await eventually("it arrives") { app.door.current?.said.isEmpty == false }
                _ = await call(.stop)
            }
            _ = await running.value
            try await eventually("the guest has gone") { app.door.guest == nil }
            XCTAssertTrue(player.isOpen, what)
            XCTAssertEqual(player.pausedAt != nil, isPaused, what)
            XCTAssertFalse(steps.isCancelled, what)
            steps.cancel()
            app.cancel()
            XCTAssertFalse(player.isOpen, "Their own stop ends it")
            await app.shutdown()
        }
    }

    /// They click on "Open animation" while Claude Code is answered, and it asks the next thing while the steps are still being fetched.
    func testThePersonGetsTheStepsOfTheirBoardMeanwhile() async throws {
        let app = try await moving()
        let still = "@board plot \"A parabola\"\n@put f x^2 \"x^2\"\n@put h 0.5 \"h\"\nIt opens upwards.\n"
        StubAPI.script([[still], Array(repeating: "And so on. ", count: 30), ["@move run h 2\n"], ["Nothing to see here."]])
        try await ask(app, "What is a parabola?")
        let player = try await player(app, "A parabola"), cost = app.ownRecord.looks.count
        StubAPI.pace = 0.1
        let running = begin(.ask("How does it work?"))
        try await eventually("it arrives") { app.door.current?.said.isEmpty == false }
        player.play()
        XCTAssertNotNil(app.stepsTask)
        try await eventually("the steps are there, and it moves") { player.isOpen }
        XCTAssertEqual(app.ownRecord.looks.count, cost, "It is no question of its own")
        app.cancel()
        _ = await running.value
        let steps = Task<Void, Never> { try? await Task.sleep(for: .seconds(30)) }
        defer { steps.cancel() }
        app.stepsTask = steps
        try await guest(app, "What is on the screen?")
        XCTAssertFalse(steps.isCancelled)
        await app.shutdown()
    }

    /// Whoever wants quiet from a board has nothing against what Claude Code has asked.
    func testEscapeEndsThePersonsPlayAndNotTheAnswerOfTheGuest() async throws {
        let app = try await moving()
        answer(Self.slope)
        try await ask(app, "What is a slope?")
        let player = try await player(app, "Closing in")
        player.replay()
        (StubAPI.answer, StubAPI.pace) = ([Self.flow, "First you sign in. "] + Array(repeating: "And so on. ", count: 8), 0.15)
        let running = begin(.ask("Draw the login"))
        try await eventually("it arrives") { app.door.current?.said.isEmpty == false }
        XCTAssertTrue(player.show.isRunning)
        XCTAssertEqual(app.drawings.motion.voice, .end, "Its steps wait for no words that were said long ago")
        _ = app.drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertFalse(player.isOpen)
        let end = await running.value
        XCTAssertTrue(end.text.hasSuffix("And so on."), end.text)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Closing in", "Login"])
        await app.shutdown()
    }

    // MARK: - Words

    /// Nothing is said, so nothing is written along, and the slip says who uses the Mac.
    func testNoCaptionTakesThePlaceOfTheSlip() async throws {
        let app = try await open()
        app.defaults.set(true, forKey: Switch.captions.rawValue)
        (StubAPI.answer, StubAPI.pace) = (["First you sign in. ", "Then you choose a name. ", "That is all."], 0.4)
        var slips: [String] = []
        let watch = app.speaker.paper.$slip.sink { slip in if let slip { slips += [slip.text.words] } }
        defer { watch.cancel() }
        try await guest(app, "How does it work?")
        XCTAssertEqual(slips, ["Claude Code: “How does it work?”"])
        XCTAssertEqual([captioned, written, heard.all], [[], [], []])
        await app.shutdown()
    }
}
