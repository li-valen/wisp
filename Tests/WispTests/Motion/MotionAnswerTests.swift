import WispCanvas
import WispCore
import WispPlayer
import WispVisuals
import XCTest
@testable import Wisp

/// Whole answers with something in them that moves: along with the voice, when it is asked for, and from the shelf.
@MainActor
final class MotionAnswerTests: LaTeXTestCase {
    private static let slope = StageBoardTests.slope
    private static let still = "@board plot \"Waves\" -3..3 -2..2\n@put f sin(x) \"f\"\nIt goes up and down.\n"

    private func motionApp(_ setting: MotionSetting = .automatic) throws -> AppState {
        let app = try app()
        app.defaults.set(setting.rawValue, forKey: MotionSetting.key)
        app.drawings.motion.reducesMotion = { false }
        return app
    }

    private func stage(on app: AppState) throws -> Stage { try XCTUnwrap(app.drawings.boards.last?.board.stage) }

    // MARK: - The voice

    /// The steps of a board go by the one place that marks and captions go by as well, in the letters of the answer.
    func testTheVoiceSaysHowFarItIs() async throws {
        let app = try motionApp()
        var places: [VoicePlace] = []
        let tell = try XCTUnwrap(app.speaker.onMove)
        app.speaker.onMove = {
            tell()
            places.append(app.drawings.motion.voice)
        }
        StubAPI.answer = [Self.slope]
        app.ask("What is a slope?")
        try await eventually("it was answered", within: 15) { app.phase == .idle && !places.isEmpty }
        let cue = try stage(on: app).steps[0].cue
        XCTAssertEqual(cue, VoicePlace.start.after("Take two points on the curve."))
        let end = cue.after("Now one slides into the other.")
        XCTAssertEqual(places, places.sorted())
        XCTAssertTrue(places.contains { cue <= $0 && $0 < end }, "a sentence ends where the step begins: \(places)")
        XCTAssertEqual(places.last, end)
        XCTAssertEqual(app.drawings.motion.voice, .end)
        await app.shutdown()
    }

    /// Marks, captions and steps count the same letters, whatever script they are in, and a slip has all of those of its sentence.
    func testAWrittenAnswerCountsTheSame() {
        for sentence in ["Take two points on the curve, and the line through them, and then a third point, and look at what the line does when they come together at last, which takes a while to say.", "Der Winkel α ist 90°, naïve Leser!", "यह एक रेखा है।"] {
            let slips = SlipText.pieces(of: sentence)
            XCTAssertEqual(slips.reduce(VoicePlace.start) { $0.after($1.words) }, VoicePlace.start.after(sentence))
            XCTAssertEqual(sentence.letterCount, VoicePlace.start.after(sentence).letters)
        }
    }

    func testANewQuestionAndEscapeEndIt() async throws {
        let app = try motionApp()
        open(Self.slope, on: app)
        app.drawings.motion.voiceEnded()
        app.cancel()
        XCTAssertFalse(app.drawings.motion.isOpen)
        let player = try XCTUnwrap(app.drawings.motion.player(for: app.drawings.boards[0].id))
        XCTAssertFalse(player.isOpen)
        await app.shutdown()
    }

    // MARK: - Sentences

    func testSentencesAboutMovementNeedNoClaude() async throws {
        let app = try motionApp()
        open(Self.slope, on: app)
        let id = app.drawings.boards[0].id
        XCTAssertEqual(app.drawings.shownMotion, id)
        for sentence in ["Animate it", "Play it again", "Show it moving"] { XCTAssertEqual(app.ownAnswer(to: Sentence(text: sentence)), .done, sentence) }
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "pause", isAboutScreen: true)))
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "pause")), "its card is in no window here, so nothing moved")
        app.drawings.lookAway()
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Play it again")), "something else was shown")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Animate it")), .done, "and this can mean nothing else")
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Animate how a determinant changes")))
        XCTAssertTrue(app.mayAnswerItself("animate"))
        open("@clear\n" + LaTeXTestCase.flow, on: app)
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Animate it")), "no such board")
        XCTAssertFalse(app.mayAnswerItself("animate"))
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Beginning to talk has ended it already.
    func testPauseIsUnderstoodAfterTheMovementEnded() async throws {
        let app = try motionApp()
        open("@board plane \"Shear\"\n@matrix 1 1 0 1\nIt leans.", on: app)
        XCTAssertTrue(app.drawings.motion.isOpen)
        app.ask("pause")
        XCTAssertEqual(app.phase, .idle)
        XCTAssertFalse(app.drawings.motion.isOpen)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testWithTheSettingNeverItSaysWhereThatIs() async throws {
        let app = try motionApp(.never)
        open(Self.slope, on: app)
        guard case let .says(words)? = app.ownAnswer(to: Sentence(text: "Animate it")) else { return XCTFail("nothing was said") }
        XCTAssertTrue(words.contains("More"), words)
        XCTAssertFalse(app.drawings.motion.isOpen)
        await app.shutdown()
    }

    func testTheSettingIsReadEachTime() throws {
        let app = try motionApp()
        XCTAssertEqual(app.drawings.motion.setting(), .automatic)
        app.defaults.set("whenAsked", forKey: MotionSetting.key)
        XCTAssertEqual(app.drawings.motion.setting(), .whenAsked)
        app.defaults.set("something else", forKey: MotionSetting.key)
        XCTAssertEqual(app.drawings.motion.setting(), .automatic)
    }

    // MARK: - Steps that are fetched

    func testAStillPictureGetsItsStepsFromClaude() async throws {
        let app = try motionApp()
        open(Self.still, on: app)
        let before = try stage(on: app)
        StubAPI.answer = ["@move trace f \"From left ", "to right\"\n@put g x"]
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Animate it")), .done)
        try await eventually("the steps are here") { try stage(on: app).steps.count == 1 }
        XCTAssertEqual(StubAPI.questions.count, 1)
        let asked = try asked()
        XCTAssertTrue(asked.contains("@put f sin(x)"), asked)
        XCTAssertTrue(asked.contains("Show how this comes about"), asked)
        let after = try stage(on: app)
        XCTAssertEqual(after.things, before.things, "only steps count")
        XCTAssertEqual(after.view, before.view)
        XCTAssertEqual(app.lastReply, "", "that was no answer")
        XCTAssertEqual(app.shelf.entries.first?.lines.last, "@move trace f \"From left to right\"")
        XCTAssertEqual(app.record.shown.count, 1, "but it was a question, and is counted with what is shown")
        await app.shutdown()
    }

    func testStepsThatMakeNoSenseChangeNothing() async throws {
        let app = try motionApp()
        open(Self.still, on: app)
        let before = app.drawings.boards
        StubAPI.answer = ["I cannot move that."]
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Animate it")), .done)
        try await eventually("it was asked") { StubAPI.questions.count == 1 }
        let player = try XCTUnwrap(app.drawings.motion.player(for: before[0].id))
        try await eventually("it gave up") { player.rest.face == .failed }
        XCTAssertEqual(app.drawings.boards, before)
        await app.shutdown()
    }

    /// The next question ends it, and so does Escape. Nothing begins to move after that.
    func testANewQuestionEndsTheFetching() async throws {
        let app = try motionApp()
        open(Self.still, on: app)
        (StubAPI.answer, StubAPI.pace) = (["@move ", "trace ", "f ", "\"From ", "left ", "to ", "right\""], 0.3)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Animate it")), .done)
        try await eventually("it was asked") { StubAPI.questions.count == 1 }
        app.cancel()
        XCTAssertEqual(app.stepsTask?.isCancelled, true)
        await app.stepsTask?.value
        XCTAssertEqual(try stage(on: app).steps.count, 0)
        XCTAssertNil(app.notice, "nothing went wrong")
        await app.shutdown()
    }

    // MARK: - Films

    func testAFilmIsMadeWhenItIsAskedForAndOnlyThen() async throws {
        let app = try motionApp()
        app.boardFolder = folder.appending(path: "films")
        open(Self.slope, on: app)
        let board = try XCTUnwrap(app.drawings.boards.first), films = app.drawings.films
        XCTAssertEqual(AnswerSplitter.joined(board.words), "Take two points on the curve. Now one slides into the other.")
        XCTAssertNotNil(app.speaker.narration(of: board.words))
        XCTAssertNil(app.speaker.narration(of: ""))
        XCTAssertEqual(films.films, [:])
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Make a video")), .done)
        XCTAssertTrue(films.isMaking(board.id))
        app.drawings.close(board.id)
        XCTAssertTrue(app.mayAnswerItself("stop the vid"), "also without its board")
        films.cancel(board.id)
        XCTAssertEqual(films.films, [:])
        open("@clear\n" + Self.still, on: app)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Make a video")), .says("Nothing moves on this board."))
        await app.shutdown()
    }

    /// The slip is beside the board, so without that one nobody would know.
    func testWhoeverHasClosedTheBoardHearsThatItsFilmIsThere() async throws {
        let app = try motionApp()
        open(Self.slope, on: app)
        let end = try XCTUnwrap(app.drawings.films.onEnd), film = VideoProgress.done(folder.appending(path: "Closing in.mp4"))
        end(app.drawings.boards[0].id, film)
        XCTAssertNil(app.notice)
        end(UUID(), film)
        XCTAssertEqual(app.notice, "The video is saved.")
        end(UUID(), .failed("The disk is full."))
        XCTAssertEqual(app.notice, "The disk is full.")
        await app.shutdown()
    }

    /// Whoever forgets the conversation forgets what was said, also about a board that stays.
    func testAPinnedBoardForgetsItsWords() async throws {
        let app = try motionApp()
        open(Self.slope, on: app)
        app.drawings.togglePin(app.drawings.boards[0].id)
        app.clearHistory()
        XCTAssertEqual(app.drawings.boards.map(\.words), [""])
        await app.shutdown()
    }

    // MARK: - The shelf

    func testComesBackFromTheShelfAsItWas() async throws {
        let app = try motionApp()
        open(Self.slope, on: app)
        let board = try XCTUnwrap(app.drawings.boards.first), entry = try XCTUnwrap(app.shelf.entries.first)
        XCTAssertEqual([entry.title, entry.kind], ["Closing in", "plot"])
        app.drawings.close(board.id)
        XCTAssertNil(app.drawings.motion.player(for: board.id))
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Bring back the plot")), .done)
        let back = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(back.id, board.id)
        XCTAssertEqual(StageText.lines(of: try XCTUnwrap(back.board.stage)), StageText.lines(of: try XCTUnwrap(board.board.stage)))
        XCTAssertEqual(back.paper, board.paper)
        XCTAssertNotNil(app.drawings.motion.player(for: board.id))
        XCTAssertEqual(app.drawings.shownMotion, board.id)
        await app.shutdown()
    }

    // MARK: - Pictures and videos

    /// What is saved is what is seen: the moment at which it was paused, and the finished picture otherwise.
    func testAPausedMomentIsSavedAsItIsSeen() async throws {
        let app = try motionApp(.whenAsked)
        open(Self.slope, on: app)
        let board = try XCTUnwrap(app.drawings.boards.first), length = try XCTUnwrap(board.laidOut.scene).length
        func png(_ moment: Double?) throws -> Data { try BoardExport.png(BoardSheet(title: "A", date: .now, laidOut: board.laidOut, paper: board.paper, moment: moment)) }
        XCTAssertNotEqual(try png(0), try png(nil))
        XCTAssertNotEqual(try png(0), try png(length / 2))
        XCTAssertNil(app.drawings.motion.player(for: board.id)?.pausedAt, "nothing plays now")
        await app.shutdown()
    }

    func testAVideoCanBeSilentAndCanBeStopped() async throws {
        let app = try motionApp(.whenAsked)
        open(Self.slope, on: app)
        var orders: [Bool] = []
        app.drawings.onFilm = { orders.append($1) }
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Make a video")), .done)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Make a silent video")), .done)
        XCTAssertEqual(orders, [false, true])
        XCTAssertNil(app.motionAnswer(to: Sentence(text: "Stop the video")), "none is being made")
        let board = try XCTUnwrap(app.drawings.boards.first)
        app.drawings.films.make(VideoOrder(try XCTUnwrap(board.laidOut.picture), title: "A", id: board.id), with: Endless())
        XCTAssertEqual(app.motionAnswer(to: Sentence(text: "Stop the video")), .done)
        XCTAssertFalse(app.drawings.films.isMaking(board.id))
        await app.shutdown()
    }

    private struct Endless: VideoMaker {
        func progress(of _: VideoOrder) -> AsyncStream<VideoProgress> { AsyncStream { $0.yield(.making(0.1)) } }
    }

    // MARK: - What Claude is told

    func testTheInstructionsTeachStagesAndNoMore() {
        let prompt = VoicePrompt.system(isDrawing: true)
        XCTAssertTrue(prompt.contains(StagePrompt.examples))
        XCTAssertFalse(VoicePrompt.system(isDrawing: false).contains("@put"))
        XCTAssertFalse(prompt.contains("Show how this comes about"), "that is only for whoever asks to see it move")
    }
}
