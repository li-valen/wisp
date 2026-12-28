import WispVisuals
import XCTest
@testable import WispPlayer

@MainActor
final class StagePlayerTests: PlayerTestCase {
    private let screen = FakeScreen()

    // MARK: - By itself, along with the voice

    func testWaitsWithTheFinishedPictureForItsWords() async throws {
        let player = try open(Self.spoken, screen: screen)
        await pass(2)
        XCTAssertFalse(player.isOpen)
        XCTAssertEqual(player.rest.face, .bare, "a button would only flicker")
        XCTAssertFalse(clock.isRunning)
        desk.voiceReached(VoicePlace.start.after("Take two points on the curve."))
        XCTAssertTrue(player.isOpen)
        XCTAssertTrue(desk.isOpen)
        await pass(HandClock.frame * 2)
        XCTAssertTrue(screen.isCovering, "it starts with the next frame, and not a tenth of a second later")
    }

    func testTheSecondStepWaitsForItsWordsAndNoClockRunsMeanwhile() async throws {
        let player = try open(Self.spoken, screen: screen)
        await pass(1)
        let cues = player.scene.reel.beats.map(\.step.cue)
        desk.voiceReached(cues[0])
        await pass(4)
        XCTAssertEqual(player.show.phase, .waiting)
        XCTAssertFalse(clock.isRunning)
        let prints = screen.prints.count
        await pass(3)
        XCTAssertEqual(screen.prints.count, prints, "nothing is drawn while it waits")
        desk.voiceEnded()
        XCTAssertTrue(player.show.isRunning)
        await pass(3)
        XCTAssertFalse(player.isOpen)
        XCTAssertNil(player.leftAt, "it was seen to its end")
        XCTAssertEqual(player.rest.face, .offer(.again))
    }

    func testTheFinishedPictureIsSeenBeforeAnythingMoves() async throws {
        let player = try open("@board plot \"A\" 0..1 0..1 play\n@put f x\n@move trace f", screen: screen)
        XCTAssertFalse(player.isOpen)
        await pass(MotionDesk.firstLook - 0.1)
        XCTAssertFalse(player.isOpen)
        await pass(0.15)
        XCTAssertTrue(player.isOpen)
    }

    func testABoardFromTheShelfPlaysOnceItsCardIsThere() async throws {
        let player = try open(Self.spoken, .reopened)
        desk.voiceEnded()
        await pass(2)
        XCTAssertFalse(player.isOpen, "nobody can see it yet")
        player.attach(screen)
        await pass(MotionDesk.firstLook + 0.1)
        XCTAssertTrue(player.isOpen)
    }

    /// Claude writes faster than Wisp talks, but not always.
    func testStepsThatComeLateGoOn() async throws {
        let id = UUID(), lines = "@board plot \"A\" 0..1 0..1 play\n@put h 1\n@put f h*x\n@move run h 2"
        let player = try open(lines, id: id, screen: screen)
        await pass(3)
        XCTAssertFalse(player.isOpen)
        desk.show(try scene(lines + "\nAnd now this.\n@move trace f"), for: id, .arrived)
        await pass(1)
        XCTAssertFalse(player.isOpen, "its words were not said")
        desk.voiceEnded()
        XCTAssertTrue(player.isOpen)
        XCTAssertGreaterThanOrEqual(player.show.time(at: clock.now + 1), player.scene.reel.beats[1].start, "what was seen is not played twice")
    }

    func testNothingBeginsAgainOnceSomebodyEndedIt() async throws {
        let id = UUID(), lines = "@board plot \"A\" 0..1 0..1 play\n@put h 1\n@put f h*x\n@move run h 2"
        let player = try open(lines, id: id, screen: screen)
        await pass(1.5)
        player.click()
        XCTAssertFalse(player.isOpen)
        desk.show(try scene(lines + "\n@move trace f"), for: id, .arrived)
        await pass(1)
        XCTAssertFalse(player.isOpen)
    }

    func testNothingBeginsAfterEscape() async throws {
        let player = try open(Self.spoken, screen: screen)
        await pass(1)
        XCTAssertFalse(desk.quiet(), "nothing had moved")
        desk.voiceEnded()
        await pass(1)
        XCTAssertFalse(player.isOpen)
        XCTAssertEqual(player.rest.face, .offer(.animation), "and it can still be seen")
    }

    /// Claude begins the board anew under its title while the old one still plays.
    func testAnotherPictureUnderTheSameTitleEndsThePlay() async throws {
        let id = UUID(), player = try open(Self.offered, id: id, screen: screen)
        player.play()
        await pass(0.5)
        desk.show(try scene(Self.still), for: id, .arrived)
        await pass(1)
        XCTAssertFalse(player.isOpen)
        XCTAssertFalse(desk.isOpen)
        XCTAssertFalse(screen.isCovering)
        XCTAssertEqual(player.rest.face, .bare)
    }

    // MARK: - When somebody asks

    func testTheButtonOpensItAndItEndsByItself() async throws {
        let player = try open(Self.offered, screen: screen)
        XCTAssertEqual(player.rest.face, .offer(.animation))
        let pill = player.strip.frame(of: .play)
        XCTAssertTrue(player.press(at: CGPoint(x: pill.midX, y: pill.midY)))
        await pass(0.5)
        XCTAssertTrue(player.show.isRunning)
        await pass(player.scene.reel.length)
        XCTAssertFalse(player.isOpen)
        XCTAssertFalse(desk.isOpen)
        await pass(1)
        XCTAssertFalse(screen.isCovering)
        XCTAssertFalse(clock.isRunning)
        XCTAssertFalse(clock.isWaited, "nothing is left to do")
        XCTAssertEqual(player.rest.face, .offer(.again))
    }

    func testSlowerAndFasterBeginAgainAndStopAtTheLastSpeed() async throws {
        let player = try open(Self.offered, screen: screen)
        for (slower, speed) in [(true, Speed.slow), (true, .slow), (false, .usual), (false, .fast), (false, .fast), (true, .usual)] {
            player.replay(slower: slower)
            XCTAssertEqual(player.show.speed, speed)
            XCTAssertTrue(player.show.isRunning)
            XCTAssertEqual(player.show.time(at: clock.now), 0, "from the start")
            await pass(0.5)
            XCTAssertGreaterThan(player.show.time(at: clock.now), 0)
        }
    }

    func testAClickOnThePaperEndsItAndTheNextOnePlaysItAgain() async throws {
        let player = try open(Self.offered, screen: screen)
        await pass(1)
        player.click()
        XCTAssertTrue(player.isOpen)
        player.click()
        XCTAssertTrue(player.isOpen, "the second click of two was meant for what was there before")
        await pass(1)
        player.click()
        XCTAssertFalse(player.isOpen)
        XCTAssertEqual(player.leftAt, 0)
        await pass(1)
        player.click()
        XCTAssertTrue(player.isOpen)
    }

    func testPauseScrubAndSpeed() async throws {
        let player = try open(Self.offered, screen: screen)
        player.play()
        await pass(1)
        func press(_ button: StripButton) {
            let frame = player.strip.frame(of: button)
            XCTAssertTrue(player.press(at: CGPoint(x: frame.midX, y: frame.midY)))
        }
        XCTAssertNil(player.pausedAt)
        press(.play)
        XCTAssertEqual(player.show.phase, .paused)
        await pass(1)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(player.pausedAt, player.show.time(at: clock.now))
        press(.track)
        player.drag(to: CGPoint(x: player.strip.track.end + 40, y: 0))
        player.release()
        XCTAssertEqual(player.show.part(at: 0), 1)
        player.drag(to: .zero)
        XCTAssertEqual(player.show.part(at: 0), 1, "it was let go")
        press(.speed)
        XCTAssertEqual(player.show.speed, .slow)
        press(.play)
        XCTAssertTrue(player.show.isRunning, "from the end it starts over")
        await pass(1.12)
        XCTAssertEqual(player.show.time(at: clock.now), 0.5, accuracy: 0.05)
    }

    /// "Pause" is a sentence like any other, and the first word of each ends what moves.
    func testPauseIsWhereItWasWhenSomebodyBeganToTalk() async throws {
        let player = try open(Self.offered, screen: screen)
        XCTAssertFalse(desk.mayFreeze)
        player.play()
        await pass(1)
        let time = player.show.time(at: clock.now)
        desk.quiet()
        await pass(1.5)
        desk.quiet()
        XCTAssertFalse(player.isOpen)
        XCTAssertTrue(desk.mayFreeze)
        desk.freeze()
        XCTAssertEqual(player.show.phase, .paused)
        await pass(1)
        XCTAssertEqual(player.show.time(at: clock.now), time, accuracy: 0.02)
        XCTAssertTrue(screen.isCovering)
        XCTAssertFalse(clock.isRunning)
        desk.quiet()
        await pass(MotionDesk.memory + 1)
        XCTAssertFalse(desk.mayFreeze, "by now it means something else")
    }

    func testAPressBesideTheStripIsForTheCard() throws {
        let player = try open(Self.offered, screen: screen)
        XCTAssertFalse(player.press(at: CGPoint(x: 200, y: 200)))
        XCTAssertFalse(try open(Self.still, screen: FakeScreen()).press(at: CGPoint(x: 560, y: 440)))
    }

    // MARK: - Hover to hold

    /// What began by itself runs through, wherever the pointer is. A small move of the hand must not take the finished picture away for good.
    func testAPlayThatNobodyAskedForIsNotHeld() async throws {
        let player = try open(Self.spoken, screen: screen)
        desk.voiceEnded()
        await pass(MotionDesk.firstLook + 0.3)
        XCTAssertTrue(player.show.isRunning)
        for step in 0 ..< 4 {
            player.pointerMoved(to: CGPoint(x: 200 + step, y: 200))
            await pass(0.3)
        }
        XCTAssertFalse(player.show.isHeld)
        await pass(8)
        XCTAssertFalse(player.isOpen)
    }

    /// And one that is held goes on after a while.
    func testNothingIsHeldForGood() async throws {
        let player = try open(Self.offered, screen: screen)
        player.play()
        await pass(0.3)
        player.pointerMoved(to: CGPoint(x: 200, y: 200))
        await pass(MotionDesk.dwell + 0.05)
        XCTAssertTrue(player.show.isHeld)
        await pass(MotionDesk.longestHold + 0.1)
        XCTAssertFalse(player.show.isHeld)
        await pass(10)
        XCTAssertFalse(player.isOpen)
    }

    /// The question for the steps was ended by another one. Then nothing has failed.
    func testStepsThatNobodyWaitsForDoNotFail() throws {
        let id = UUID(), player = try open("@board plot \"A\" 0..1 0..1 offer\n@put f x", id: id, screen: screen)
        desk.onWantsSteps = { _ in true }
        desk.answerEnded()
        player.play()
        XCTAssertEqual(player.rest.face, .asking)
        desk.quiet()
        desk.stepsFailed(id)
        XCTAssertNotEqual(player.rest.face, .failed)
        desk.onWantsSteps = { _ in false }
        player.play()
        XCTAssertEqual(player.rest.face, .failed)
    }

    func testThePointerHoldsItWhenItComesToRestOnThePicture() async throws {
        let player = try open(Self.offered, screen: screen)
        player.play()
        await pass(0.5)
        for step in 0 ..< 20 {
            player.pointerMoved(to: CGPoint(x: 200 + step * 5, y: 200))
            await pass(HandClock.frame * 2)
        }
        XCTAssertTrue(player.show.isRunning, "it is only on its way")
        await pass(0.3)
        XCTAssertTrue(player.show.isHeld)
        XCTAssertFalse(clock.isRunning)
        player.pointerMoved(to: player.strip.frame.origin)
        XCTAssertTrue(player.show.isRunning, "the strip is no picture")
        player.pointerMoved(to: CGPoint(x: 200, y: 200))
        await pass(0.3)
        player.pointerMoved(to: nil)
        XCTAssertTrue(player.show.isRunning)
    }

    func testAPointerThatWasThereHoldsNothing() async throws {
        let player = try open(Self.offered, screen: screen)
        player.pointerMoved(to: CGPoint(x: 200, y: 200))
        player.click()
        player.pointerMoved(to: CGPoint(x: 210, y: 200))
        await pass(1)
        XCTAssertTrue(player.show.isRunning)
        XCTAssertFalse(player.show.isHeld)
    }

    // MARK: - Reduce Motion, and no steps

    func testShowsStillPicturesWithReduceMotion() async throws {
        desk.reducesMotion = { true }
        let player = try open(Self.offered, screen: screen)
        XCTAssertEqual(player.rest.face, .offer(.steps))
        player.play()
        await pass(1)
        XCTAssertFalse(clock.isRunning, "nothing runs between two pictures")
        let prints = screen.prints.count
        await pass(0.3)
        XCTAssertEqual(screen.prints.count, prints)
        XCTAssertEqual(player.show.time(at: clock.now), 0)
        await pass(1)
        XCTAssertEqual(player.show.time(at: clock.now), player.scene.reel.keyTimes[1])
        await pass(2.5)
        XCTAssertFalse(player.isOpen)
        XCTAssertFalse(clock.isWaited && clock.isRunning)
        let other = FakeScreen(), unasked = try open(Self.spoken, screen: other)
        desk.voiceEnded()
        await pass(1)
        XCTAssertFalse(unasked.isOpen, "nothing plays by itself")
    }

    func testFetchesTheStepsWhenSomebodyWantsToSeeThem() async throws {
        var asked: [UUID] = []
        desk.onWantsSteps = { asked.append($0); return true }
        let id = UUID(), lines = "@board plot \"A\" 0..1 0..1 offer\n@put f x"
        let player = try open(lines, id: id, screen: screen)
        XCTAssertEqual(player.rest.face, .bare, "they may be on their way")
        desk.answerEnded()
        XCTAssertEqual(player.rest.face, .offer(.animation))
        player.click()
        XCTAssertEqual(asked, [], "a click on the paper asks nobody")
        player.play()
        player.play()
        XCTAssertEqual(asked, [id])
        XCTAssertEqual(player.rest.face, .asking)
        desk.stepsFailed(id)
        XCTAssertEqual(player.rest.face, .failed)
        await pass(MotionDesk.regret + 0.1)
        XCTAssertEqual(player.rest.face, .offer(.animation))
        player.play()
        let stage = try XCTUnwrap(stages(lines).last).taking(stepsFrom: [try StageLineReader.step("@move trace f")])
        desk.show(StageScene(Reel(stage), painters: []), for: id, .none)
        XCTAssertTrue(player.isOpen)
    }

    func testTheSettingNeverMeansNothingToPress() async throws {
        desk.setting = { .never }
        let player = try open(Self.spoken, screen: screen)
        desk.voiceEnded()
        await pass(1)
        player.click()
        XCTAssertFalse(player.isOpen)
        XCTAssertEqual(player.rest.face, .bare)
        XCTAssertFalse(player.isOffered)
        desk.setting = { .whenAsked }
        desk.settingChanged()
        XCTAssertEqual(player.rest.face, .offer(.animation))
    }

    func testLightsNothingOfTheAnswerBefore() throws {
        let player = try open(Self.spoken + "\n@focus l\nThat is the tangent.", screen: screen)
        desk.voiceEnded()
        desk.answerBegins()
        desk.voiceEnded()
        XCTAssertNil(player.rest.lit)
    }

    func testLightsWhatTheVoicePointsAt() throws {
        let answer = Self.spoken + "\n@focus l\nThat is the tangent."
        let player = try open(answer, screen: screen)
        XCTAssertNil(player.rest.lit)
        desk.voiceEnded()
        XCTAssertEqual(player.rest.lit, "l")
        XCTAssertTrue(LitStage(scene: player.scene, lit: "l").groups(.light).contains { $0.id == "@light l" })
    }
}

/// One line as Claude writes it.
enum StageLineReader {
    static func step(_ line: String) throws -> StageCommand {
        var splitter = VisualSplitter()
        for case let .stage(command) in splitter.feed(line + "\n") + splitter.finish() { return command }
        throw CocoaError(.formatting)
    }
}
