import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Short sentences in the middle of an answer that still has something to show: a mark that waits for its words, or a board that plays.
@MainActor
final class BesideDrawingTests: TogetherTestCase {
    private final class Device: @unchecked Sendable {
        private let lock = NSLock()
        private var now = SoundLevel(volume: 0.5, isMuted: false)
        var level: SoundLevel { get { lock.withLock { now } } set { lock.withLock { now = newValue } } }
    }

    private static let sentences = ["It is up here on the right.", "In the list you choose this one.", "And that is all there is to it."]
    private static let export = "@circle 600 500 80 40 \"Export\"\n"
    private static let two = "@circle 100 100 80 40 \"Share\"\n" + sentences[0] + "\n" + export + sentences[1] + "\n" + sentences[2]
    private static let slope = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
        + sentences[0] + "\n@move run h 1.5 slow\n" + sentences[1] + "\n" + sentences[2]

    private let hands = NotedHands(), device = Device(), card = SeenCard()

    /// - Parameter replies: What Claude writes, one for each question.
    private func opened(_ replies: String..., hearing words: String? = nil) async throws -> AppState {
        StubAPI.reset()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        voice = patient(1.2, canPause: true)
        let app = try await wisp(hands, hearing: words)
        app.drawings.motion.reducesMotion = { false }
        app.instant.knob = SoundKnob(level: { [device] in device.level }, turn: { [device] level in
            device.level = level
            return true
        })
        return app
    }

    /// Returns while the first mark is there and the second still waits.
    private func marking(_ app: AppState) async throws {
        app.ask("Where is it?")
        try await eventually("the first mark, and all of it is here") { self.marks(app) == ["Share"] && app.draft == nil }
        XCTAssertEqual(app.drawings.screens.flatMap(\.waiting).count, 1)
    }

    /// Returns while the board plays, with the player of it.
    private func playing(_ app: AppState) async throws -> StagePlayer {
        app.ask("What is a slope?")
        try await eventually("the board is there") { app.drawings.boards.last?.board.stage != nil }
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        return player
    }

    // MARK: - The volume

    /// Nothing on the screen has moved, so the second mark still comes with its words.
    func testTheVolumeTakesNoMarkThatWaits() async throws {
        for isSaid in [false, true] {
            companion.forget()
            let app = try await opened(Self.two, hearing: "volume 40")
            try await marking(app)
            if isSaid {
                app.beginListening()
                try await Task.sleep(for: .milliseconds(500))
                app.finishListening()
            } else { app.ask("volume 40") }
            try await eventually("it was turned") { self.device.level.volume == 0.4 }
            try await eventually("the second mark, isSaid \(isSaid)") { self.marks(app) == ["Export"] }
            XCTAssertEqual(heard.all.last, Self.sentences[1])
            try await finish(app)
            XCTAssertEqual(companion.drawn, 2)
            XCTAssertFalse(heard.all.contains { $0.hasPrefix("Volume") })
            await app.shutdown()
        }
    }

    func testTheVolumeEndsNoPlay() async throws {
        let app = try await opened(Self.slope)
        let player = try await playing(app)
        app.ask("volume 40")
        try await eventually("it was turned") { self.device.level.volume == 0.4 }
        XCTAssertTrue(player.isOpen)
        try await eventually("it goes on with the answer") { player.show.isRunning && app.paused == nil }
        try await finish(app)
        XCTAssertNil(player.leftAt, "It was seen to its end")
        await app.shutdown()
    }

    // MARK: - Copying

    /// Nothing changes for the answer but what they get at its end.
    func testCopyYourAnswerLeavesWhatWaitsAndWhatPlays() async throws {
        let app = try await opened()
        (StubAPI.answer, StubAPI.pace) = (Self.two.components(separatedBy: "\n").map { $0 + "\n" }, 0.3)
        app.ask("Where is it?")
        try await eventually("the first mark") { self.marks(app) == ["Share"] && app.draft != nil }
        app.ask("copy your answer")
        try await eventually("the second mark") { self.marks(app) == ["Export"] }
        try await finish(app)
        XCTAssertEqual(copied, [Self.sentences.joined(separator: " ")])
        await app.shutdown()
    }

    // MARK: - What ends the answer

    /// "Pause" with nothing that moves is for the voice, and what waits goes with it.
    func testCancelThatTakesTheMarkAndWhatWaits() async throws {
        for words in ["cancel that", "stop"] {
            companion.forget()
            let app = try await opened(Self.two)
            try await marking(app)
            app.ask(words)
            try await eventually("it is over") { app.phase == .idle }
            XCTAssertEqual(marks(app), [], words)
            XCTAssertTrue(app.drawings.answer.queue.isEmpty, words)
            let said = heard.all.count
            try await Task.sleep(for: .milliseconds(1500))
            XCTAssertEqual([companion.drawn, heard.all.count], [1, said], words)
            XCTAssertEqual(StubAPI.questions.count, 1, words)
            await app.shutdown()
        }
    }

    func testCancelThatEndsThePlay() async throws {
        let app = try await opened(Self.slope)
        let player = try await playing(app)
        app.ask("cancel that")
        try await eventually("it is over") { app.phase == .idle }
        XCTAssertFalse(player.isOpen)
        XCTAssertEqual([StubAPI.questions.count, hands.performed.count], [1, 0])
        await app.shutdown()
    }

    /// Wisp has typed nothing, so no key takes back what the person has written. Claude hears what was shown.
    func testUndoThatPressesNoKey() async throws {
        for isPlaying in [false, true] {
            let app = try await opened(isPlaying ? Self.slope : Self.two, "Nothing was written.")
            if isPlaying { _ = try await playing(app) } else { try await marking(app) }
            app.ask("undo that")
            try await finish(app)
            XCTAssertEqual(hands.performed, [], "isPlaying \(isPlaying)")
            XCTAssertEqual(StubAPI.questions.count, 2, "isPlaying \(isPlaying)")
            await app.shutdown()
        }
    }

    // MARK: - Keys, Escape and pairs of things

    /// The key goes to the app in front, and only the marks were measured in an old picture. The board goes on.
    func testAKeyBesideAnAnswerTakesWhatWaitsAndNotThePlay() async throws {
        let app = try await opened(Self.two, Self.slope)
        try await marking(app)
        app.ask("press command B")
        try await eventually("it was pressed") { self.hands.performed.count == 1 && app.paused == nil }
        XCTAssertEqual(marks(app), [])
        try await finish(app)
        XCTAssertEqual(companion.drawn, 1)
        XCTAssertEqual(heard.all.last, Self.sentences[2], "The answer goes on")
        let player = try await playing(app)
        app.ask("press command B")
        try await eventually("it was pressed") { self.hands.performed.count == 2 && app.paused == nil }
        XCTAssertTrue(player.show.isRunning)
        app.cancel()
        await app.shutdown()
    }

    /// Escape while something is done beside an answer that plays: the task has it, and pressed twice all of it is over.
    func testEscapeTwiceEndsTheCommandTheAnswerAndThePlay() async throws {
        hands.slows = { _ in .seconds(5) }
        let app = try await opened(Self.slope)
        let player = try await playing(app)
        app.ask("press command B")
        try await eventually("it is pressed") { self.hands.performed.count == 1 && app.drawings.isActing }
        XCTAssertFalse(DrawingWindows.takesEscape(
            for: app.drawings.boards, isPointerOnBoard: true, isPanelTyping: false, isActing: app.drawings.isActing, isTalking: true, isMoving: true
        ), "It is for the app in front")
        hands.watcher.onStop?(.escape)
        try await eventually("all of it is over") { app.phase == .idle && app.commandAtWork == nil && !app.drawings.isActing }
        XCTAssertFalse(player.isOpen)
        XCTAssertNil(app.paused)
        XCTAssertEqual(app.notice, AppState.wordsForStopped)
        let said = heard.all.count
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(heard.all.count, said)
        await app.shutdown()
    }

    /// A task, and a board that plays from the answer before. Escape twice ends both, also in the middle of a step, and holding the keys neither.
    func testEscapeTwiceEndsATaskAndThePlayAndTheKeysDoNot() async throws {
        for isEscape in [false, true] {
            hands.slows = { _ in .zero }
            let app = try await opened(Self.slope, "Sure.\n@do key cmd+n\n")
            try await ask(app, "What is a slope?")
            let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
            player.attach(card)
            hands.slows = { _ in .seconds(5) }
            app.ask("Make a new message")
            try await eventually("it acts") { app.isActing }
            app.drawings.playAgain(app.drawings.boards[0].id)
            XCTAssertTrue(player.isOpen, "A task is no reason not to look at a board")
            if isEscape {
                hands.watcher.onStop?(.escape)
                try await eventually("both are over") { !app.isActing && !player.isOpen }
                try await eventually("it says so") { app.phase == .idle && app.notice?.hasPrefix("Stopped.") == true }
            } else {
                app.beginListening()
                try await eventually("both wait") { app.paused != nil && player.show.isHeld }
                app.abandonListening()
                XCTAssertTrue(app.isActing && player.show.isRunning)
                app.cancel()
            }
            XCTAssertEqual(app.drawings.boards.count, 1)
            await app.shutdown()
        }
    }
}
