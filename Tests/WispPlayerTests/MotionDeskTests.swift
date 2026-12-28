import AppKit
import WispVisuals
import XCTest
@testable import WispPlayer

@MainActor
final class MotionDeskTests: PlayerTestCase {
    func testOnlyOnePlaysAtATime() async throws {
        let screens = [FakeScreen(), FakeScreen()]
        let players = try screens.map { try open(Self.offered, screen: $0) }
        players[0].play()
        await pass(0.5)
        XCTAssertTrue(screens[0].isCovering)
        players[1].play()
        XCTAssertFalse(players[0].isOpen)
        XCTAssertFalse(screens[0].isCovering, "its finished picture is there at once")
        await pass(0.5)
        XCTAssertTrue(screens[1].isCovering)
        XCTAssertTrue(players[1].show.isRunning)
        XCTAssertTrue(desk.isOpen)
    }

    /// Claude has written both long before the voice is through with the first.
    func testTheSecondOfTwoBoardsWaitsForItsWords() async throws {
        desk.answerBegins()
        let screens = [FakeScreen(), FakeScreen()], ids = [UUID(), UUID()]
        let answer = Self.spoken + "\n" + Self.spoken.replacingOccurrences(of: "Closing", with: "Once more closing")
        let all = stages(answer)
        let last = try XCTUnwrap(all.last), first = try XCTUnwrap(all.last { $0.title != last.title })
        for (index, stage) in [first, last].enumerated() {
            desk.show(StageScene(Reel(stage), painters: []), for: ids[index], .arrived).attach(screens[index])
        }
        desk.answerEnded()
        await pass(1)
        desk.voiceReached(first.steps[0].cue)
        XCTAssertEqual(ids.map { desk.player(for: $0)?.isOpen }, [true, false])
        desk.voiceReached(last.steps[0].cue)
        XCTAssertEqual(ids.map { desk.player(for: $0)?.isOpen }, [false, true])
    }

    func testAPlaneAndAStageEndEachOther() async throws {
        var ended = 0
        let plane = UUID(), screen = FakeScreen(), player = try open(Self.offered, screen: screen)
        player.play()
        desk.planeBegins(plane, seconds: 1.9) { ended += 1 }
        XCTAssertFalse(player.isOpen)
        XCTAssertTrue(desk.isOpen)
        player.play()
        XCTAssertEqual(ended, 1)
        desk.planeBegins(plane, seconds: 1.9) { ended += 1 }
        await pass(2)
        XCTAssertFalse(desk.isOpen)
        XCTAssertEqual(ended, 1, "it came to its end by itself")
        XCTAssertFalse(desk.end(plane))
        desk.planeBegins(plane, seconds: 1.9) { ended += 1 }
        XCTAssertTrue(desk.end(plane))
        XCTAssertEqual(ended, 2)
        desk.planeBegins(plane, seconds: 1.9) { ended += 1 }
        XCTAssertTrue(desk.quiet())
        XCTAssertFalse(desk.isOpen)
    }

    /// Wisp's plane is there as the finished picture first, too, and whatever ends a movement ends this one before it has begun.
    func testAPlaneIsSeenBeforeItMoves() async throws {
        var (begun, ended) = (0, 0)
        let plane = UUID()
        func arrive() { desk.planeArrives(plane, seconds: 1.9, begin: { begun += 1 }, end: { ended += 1 }) }
        arrive()
        await pass(MotionDesk.firstLook - 0.05)
        XCTAssertEqual([begun, ended], [0, 0])
        await pass(0.1)
        XCTAssertEqual([begun, ended], [1, 0])
        XCTAssertTrue(desk.isMoving)
        await pass(2)
        XCTAssertFalse(desk.isOpen || desk.isMoving)
        arrive()
        await pass(0.2)
        XCTAssertTrue(desk.quiet())
        await pass(1)
        XCTAssertEqual([begun, ended], [1, 1])
    }

    /// Escape is only taken from other apps while something moves. What was paused can stay so for an hour.
    func testAPausedPlayDoesNotKeepEscape() async throws {
        let screen = FakeScreen(), player = try open(Self.offered, screen: screen)
        player.play()
        await pass(0.3)
        XCTAssertTrue(desk.isMoving)
        player.pause()
        XCTAssertTrue(desk.isOpen)
        XCTAssertFalse(desk.isMoving)
        player.toggle()
        XCTAssertTrue(desk.isMoving)
        player.end()
        XCTAssertFalse(desk.isMoving)
    }

    func testAClosedBoardLeavesNothingBehind() async throws {
        let id = UUID(), screen = FakeScreen()
        try open(Self.offered, id: id, screen: screen).play()
        await pass(0.3)
        desk.keep([])
        XCTAssertNil(desk.player(for: id))
        XCTAssertFalse(desk.isOpen)
        XCTAssertFalse(screen.isCovering)
        XCTAssertFalse(clock.isRunning)
        XCTAssertFalse(clock.isWaited)
    }

    // MARK: - Somebody talks in the middle of the answer

    /// The keys are down, and nobody knows yet whether the answer goes on.
    func testAnAnswerThatWaitsHoldsItsBoard() async throws {
        let screen = FakeScreen(), player = try open(Self.spoken, screen: screen)
        await pass(1)
        desk.voiceReached(player.scene.reel.beats[0].step.cue)
        await pass(0.4)
        XCTAssertTrue(player.show.isRunning)
        desk.hold()
        let place = player.show.time(at: clock.now)
        XCTAssertGreaterThan(place, 0)
        await pass(1)
        let prints = screen.prints.count
        await pass(5)
        XCTAssertEqual(player.show.time(at: clock.now), place, "it waits for as long as the keys are down")
        XCTAssertEqual(screen.prints.count, prints)
        XCTAssertFalse(clock.isRunning)
        XCTAssertTrue(player.isOpen)
        // The pointer came and went, which has nothing to do with it.
        player.pointerMoved(to: CGPoint(x: 100, y: 100))
        await pass(3)
        player.pointerMoved(to: nil)
        await pass(1)
        XCTAssertEqual(player.show.time(at: clock.now), place)
        desk.letGo()
        XCTAssertTrue(player.show.isRunning)
        await pass(0.2)
        XCTAssertEqual(player.show.time(at: clock.now), place + 0.2, accuracy: 0.05, "and goes on from there")
    }

    func testNothingBeginsWhileTheAnswerWaits() async throws {
        for isHeldFirst in [true, false] {
            let screen = FakeScreen(), player = try open(Self.spoken, screen: screen)
            await pass(MotionDesk.firstLook - 0.1)
            if isHeldFirst { desk.hold() }
            desk.voiceReached(player.scene.reel.beats[0].step.cue)
            desk.hold()
            await pass(3)
            XCTAssertFalse(player.isOpen)
            desk.letGo()
            XCTAssertTrue(player.isOpen)
            desk.quiet()
        }
    }

    /// Whoever says "pause" has ended the answer with it, and means the place at which the board stood still.
    func testPauseAfterAHoldIsAboutThePlaceWhereItWasHeld() async throws {
        let screen = FakeScreen(), player = try open(Self.offered, screen: screen)
        player.play()
        await pass(0.5)
        desk.hold()
        let place = player.show.time(at: clock.now)
        await pass(2)
        XCTAssertTrue(desk.quiet())
        XCTAssertFalse(player.isOpen)
        XCTAssertTrue(desk.mayFreeze)
        desk.freeze()
        await pass(1)
        XCTAssertEqual(try XCTUnwrap(player.pausedAt), place, accuracy: 0.001)
        desk.letGo()
        XCTAssertNotNil(player.pausedAt, "a pause is no hold")
    }

    func testTheVoiceNeverGoesBack() {
        desk.answerBegins()
        XCTAssertEqual(desk.voice, .start)
        desk.voiceReached(VoicePlace(letters: 20))
        desk.voiceReached(VoicePlace(letters: 5))
        XCTAssertEqual(desk.voice, VoicePlace(letters: 20))
        desk.voiceEnded()
        XCTAssertEqual(desk.voice, .end)
    }

    /// Without a display that asks for frames, as for a window that nobody can see.
    func testItIsOverAlsoWhenNoFrameEverComes() async throws {
        let id = UUID(), blind = BlindClock(), screen = FakeScreen()
        let desk = MotionDesk(clock: blind)
        desk.setting = { .automatic }
        desk.reducesMotion = { false }
        let player = desk.show(try scene(Self.offered), for: id, .none)
        player.attach(screen)
        player.play()
        XCTAssertTrue(desk.isOpen)
        blind.pass(30)
        XCTAssertFalse(desk.isOpen)
    }
}

/// Never calls for a frame.
@MainActor
private final class BlindClock: PlayerClock {
    private(set) var now = 0.0
    private var alarms: [(time: Double, act: @MainActor () -> Void, task: Task<Void, Never>)] = []

    func start(on _: NSView?, _: @escaping (Double) -> Void) {}
    func stop() {}
    func after(_ seconds: Double, _ act: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        alarms.append((now + seconds, act, Task {}))
        return alarms[alarms.count - 1].task
    }

    func pass(_ seconds: Double) {
        now += seconds
        let due = alarms
        alarms = []
        due.filter { !$0.task.isCancelled }.forEach { $0.act() }
    }
}
