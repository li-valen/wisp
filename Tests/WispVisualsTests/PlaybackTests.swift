import XCTest
@testable import WispVisuals

final class PlaybackTests: XCTestCase {
    private func spoken() throws -> Reel {
        try reel("@board plot \"A\" 0..1 0..1\n@put h 1\n@put f h*x\nFirst words.\n@move run h 2\nAnd more words.\n@move trace f")
    }

    func testPlaysOnceAndEndsOnThePicture() throws {
        let reel = try spoken()
        var play = Playback(reel)
        XCTAssertEqual(play.time(at: 0), reel.length, "a stage starts with its finished picture")
        XCTAssertFalse(play.isRunning)
        play = play.playing(at: 100)
        XCTAssertEqual(play.time(at: 100), 0)
        XCTAssertEqual(play.time(at: 101), 1)
        play = play.advanced(to: 101, voice: .end)
        XCTAssertTrue(play.isRunning)
        play = play.advanced(to: 100 + reel.length + 0.01, voice: .end)
        XCTAssertEqual(play.phase, .still)
        XCTAssertTrue(play.hasPlayed)
        XCTAssertEqual(play.time(at: 500), reel.length)
    }

    func testWaitsForTheVoice() throws {
        let reel = try spoken()
        let cues = reel.beats.map(\.step.cue)
        XCTAssertEqual(cues, [VoicePlace.start.after("First words."), VoicePlace.start.after("First words. And more words.")])
        var play = Playback(reel).playing(at: 0, along: .start)
        XCTAssertEqual(play.phase, .waiting)
        XCTAssertEqual(play.time(at: 5), reel.length, "until the first step there is only the finished picture to see")
        play = play.advanced(to: 5, voice: cues[0])
        XCTAssertTrue(play.isRunning)
        XCTAssertEqual(play.time(at: 5), 0)
        play = play.advanced(to: 20, voice: cues[0])
        XCTAssertEqual(play.phase, .waiting)
        XCTAssertEqual(play.time(at: 30), reel.beats[1].start, accuracy: 1e-9)
        play = play.advanced(to: 30, voice: cues[1])
        XCTAssertEqual(play.time(at: 30.5), reel.beats[1].start + 0.5, accuracy: 1e-9)
        XCTAssertEqual(play.advanced(to: 40, voice: cues[1]).phase, .still)
    }

    func testDoesNotWaitWhenItIsPlayedAgain() throws {
        let play = Playback(try spoken()).playing(at: 0).advanced(to: 3, voice: .start)
        XCTAssertTrue(play.isRunning)
        XCTAssertEqual(play.time(at: 3), 3)
    }

    func testPausesAndScrubs() throws {
        let reel = try spoken()
        let paused = Playback(reel).playing(at: 0).paused(at: 1)
        XCTAssertEqual(paused.time(at: 50), 1)
        XCTAssertFalse(paused.isRunning)
        XCTAssertEqual(paused.playing(at: 50).time(at: 51), 2, "it goes on where it was")
        XCTAssertEqual(paused.seeking(to: 99).time(at: 0), reel.length)
        XCTAssertEqual(paused.seeking(to: 0.5).playing(at: 0).time(at: 0), 0.5)
        XCTAssertEqual(paused.stopped().time(at: 0), reel.length)
        XCTAssertEqual(paused.seeking(to: reel.length).playing(at: 0).time(at: 0), 0, "from the end it starts over")
    }

    func testGoesOnWhenMoreStepsArrive() throws {
        let lines = "@board plot \"A\" 0..1 0..1\n@put h 1\n@put f h*x\n@move run h 2"
        let (first, second) = (try reel(lines), try reel(lines + "\n@move trace f"))
        let running = Playback(first).playing(at: 0, along: .end)
        XCTAssertEqual(running.continuing(in: second, at: 1).time(at: 1), 1, accuracy: 1e-9)
        let over = running.advanced(to: 60, voice: .end).continuing(in: second, at: 60)
        XCTAssertTrue(over.isRunning)
        XCTAssertEqual(over.time(at: 60), second.beats[0].end, accuracy: 1e-9)
        XCTAssertEqual(Playback(first).continuing(in: second, at: 0).phase, .still)
    }

    func testAStageWithoutStepsNeverRuns() throws {
        XCTAssertFalse(Playback(try reel("@board plot \"A\" 0..1 0..1\n@put f x")).playing(at: 0).isRunning)
    }

    func testChoosesWhatToDo() throws {
        func choice(
            _ mark: String, _ steps: String, _ setting: MotionSetting = .automatic, _ occasion: MotionChoice.Occasion = .arrived, reduces: Bool = false
        ) throws -> MotionChoice {
            let reel = try reel("@board plot \"A\" 0..1 0..1 \(mark)\n@put f x\n\(steps)")
            return MotionChoice(BoardMotion(reel), occasion, setting: setting, reducesMotion: reduces)
        }
        let step = "@move trace f"
        XCTAssertEqual(try choice("play", step), .play)
        XCTAssertEqual(try choice("play", ""), .offer(needsSteps: true))
        XCTAssertEqual(try choice("offer", step), .offer(needsSteps: false))
        XCTAssertEqual(try choice("", ""), .still)
        XCTAssertEqual(try choice("play", step, .whenAsked), .offer(needsSteps: false))
        XCTAssertEqual(try choice("play", step, .never), .still)
        XCTAssertEqual(try choice("play", step, reduces: true), .offer(needsSteps: false))
        XCTAssertEqual(try choice("play", step, .automatic, .none), .offer(needsSteps: false))
        XCTAssertEqual(try choice("play", step, .automatic, .reopened), .play, "as a plane does that comes back from the shelf")
        XCTAssertEqual(try choice("offer", step, .automatic, .reopened), .offer(needsSteps: false))
    }

    /// A later answer that changes a color must not set off the old steps.
    func testOldStepsDoNotPlayAgainByThemselves() throws {
        let stage = try stage("@board plot \"A\" 0..1 0..1 play\n@put f x\n@move trace f")
        let later = stage.expectingAnswer().applying(try StageLine.command(in: "@put f x coral"))
        XCTAssertEqual(MotionChoice(BoardMotion(Reel(later)), .arrived, setting: .automatic, reducesMotion: false), .offer(needsSteps: false))
    }

    func testAPlaneIsPlayedLikeAStage() {
        let play = Playback(length: 1.6).playing(at: 10)
        XCTAssertEqual([play.time(at: 10), play.time(at: 10.8)], [0, 0.8], accuracy: 1e-9)
        XCTAssertEqual(play.advanced(to: 12, voice: .start).phase, .still, "it waits for no words")
        XCTAssertEqual(play.paused(at: 11).seeking(to: 0.4).time(at: 99), 0.4)
    }

    /// What `PlayAgain` in the app knows. No sentence may belong to two.
    private let playAgain = [
        "play it again", "play that again", "play again", "play it once more", "play it one more time", "show it again", "show that again", "show me again",
        "show me that again", "show it to me again", "show it once more", "do it again", "do that again", "run it again", "again", "once more",
        "one more time", "replay", "replay it", "replay that", "play the motion again", "run the motion again",
    ]

    func testUnderstandsShortRequests() {
        for sentence in ["Animate it.", "Can you animate this, please?", "Show it moving!", "Open animation", "Play the animation again"] {
            XCTAssertEqual(MotionRequest(sentence), .play, sentence)
        }
        XCTAssertEqual(MotionRequest("Make a video"), .video)
        XCTAssertEqual(MotionRequest("Pause."), .stop)
        XCTAssertEqual(MotionRequest("Save the video"), .video)
        XCTAssertEqual(MotionRequest("A bit slower, please"), .slower)
        XCTAssertEqual(MotionRequest("Can you play it faster?"), .faster)
        for sentence in ["Speak slower", "Slow down", "Scroll faster", "Why is it slower?"] { XCTAssertNil(MotionRequest(sentence), sentence) }
        for sentence in ["animate how a determinant changes", "play some music", "", "why does it stop there", "please", "stop", "show me"] + playAgain {
            XCTAssertNil(MotionRequest(sentence), sentence)
        }
    }

    /// Asked for every word that is heard, so that such a sentence never goes to Claude early.
    func testKnowsTheBeginningOfARequest() {
        for start in ["", "Can you", "ani", "animate", "open the", "make a vid", "play"] { XCTAssertTrue(MotionRequest.mayBecome(start), start) }
        for start in ["why", "animate how", "play some", "make a list"] { XCTAssertFalse(MotionRequest.mayBecome(start), start) }
    }
}

private func XCTAssertEqual(_ first: [Double], _ second: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(first.count, second.count, file: file, line: line)
    for (a, b) in zip(first, second) { XCTAssertEqual(a, b, accuracy: accuracy, file: file, line: line) }
}
