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
        func choice(_ mark: String, _ steps: String, _ setting: MotionSetting = .automatic, answering: Bool = true, reduces: Bool = false) throws -> MotionChoice {
            MotionChoice(try reel("@board plot \"A\" 0..1 0..1 \(mark)\n@put f x\n\(steps)"), setting: setting, isAnswering: answering, reducesMotion: reduces)
        }
        let step = "@move trace f"
        XCTAssertEqual(try choice("play", step), .play)
        XCTAssertEqual(try choice("play", ""), .offer(needsSteps: true))
        XCTAssertEqual(try choice("offer", step), .offer(needsSteps: false))
        XCTAssertEqual(try choice("", ""), .still)
        XCTAssertEqual(try choice("play", step, .whenAsked), .offer(needsSteps: false))
        XCTAssertEqual(try choice("play", step, .never), .still)
        XCTAssertEqual(try choice("play", step, reduces: true), .offer(needsSteps: false))
        XCTAssertEqual(try choice("play", step, answering: false), .offer(needsSteps: false))
    }

    func testUnderstandsShortRequests() {
        for question in ["Animate it.", "Can you animate this, please?", "play it again", "Replay", "Show it moving!"] { XCTAssertEqual(MotionRequest(question), .play, question) }
        XCTAssertEqual(MotionRequest("Make a video"), .video)
        XCTAssertEqual(MotionRequest("stop"), .stop)
        for question in ["animate how a determinant changes", "play some music", "", "why does it stop there", "please"] { XCTAssertNil(MotionRequest(question), question) }
    }
}
