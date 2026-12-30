import LiveWatchCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Sounds while Wisp works. Whatever is heard, a task and a program come to their end as if it had been quiet, unless somebody has plainly said something to Wisp.
@MainActor
final class NoiseAtWorkTests: HandsFreeTestCase {
    /// Plays for a while by itself, and notes whether it was ever held up.
    private final class Runner: ReflexRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var ends: [ReflexEnd] = [], hasRested = false, count = 0, isOn = false
        var end: ReflexEnd? { lock.withLock { ends.last } }
        var wasHeldUp: Bool { lock.withLock { hasRested } }
        var runs: Int { lock.withLock { count } }
        var isPlaying: Bool { lock.withLock { isOn } }
        var length: Duration = .seconds(4)
        func getReady(for look: ScreenLook) {}
        func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport {
            lock.withLock { (count, isOn) = (count + 1, true) }
            let end = ContinuousClock.now + length
            while .now < end, way.gate.stopReason == nil, !way.rest.breaksOff {
                if way.rest.isOn { lock.withLock { hasRested = true } }
                try? await Task.sleep(for: .milliseconds(2))
            }
            let kind: ReflexEnd = way.rest.breaksOff ? .theySpoke : way.gate.stopReason == nil ? .quiet : .stopped
            lock.withLock { (ends, isOn) = (ends + [kind], false) }
            return ReflexReport(end: kind, clicks: 12, seconds: 4)
        }
    }

    private final class PlayingHands: NotedHands, @unchecked Sendable {
        let runner = Runner()
        @MainActor override var tools: HandsTools { super.tools.with(reflexes: runner) }
    }

    private static func heard(_ words: String, voice: Double = -26, certainty: Double? = 0.95, at: Int = 300) -> SpokenScript {
        var script = says([(words, at)], voice: voice)
        script.certainty = certainty
        return script
    }

    /// What no task may take any notice of.
    private static let sounds: [(name: String, turns: [SpokenScript])] = [
        ("a noise that is read as words", [heard("en la señora se enfocó en la ciudad", certainty: 0.4), heard("stop", certainty: 0.5), heard("he is not sure", certainty: 0.6)]),
        ("stop, but unsure", [heard("stop", certainty: 0.6), heard("Stop.", certainty: 0.7)]),
        ("words without a voice", [heard("stop", voice: -90), heard("use the left one", voice: -90)]),
        ("single words", [heard("yeah"), heard("no"), heard("left"), heard("okay")]),
        ("somebody else", [heard("tell her that I am late for dinner"), heard("what do you want to eat tonight"), heard("I told him to stop the car")]),
        ("half sentences", [heard("and then the"), heard("because he")]),
        ("a voice from the next room", [heard("stop", voice: -50), heard("use the left one", voice: -50)]),
        ("a film", [says([((1 ... 60).map { "word\($0)" }.joined(separator: " "), 200)])]),
    ]

    private func playing(_ turns: [SpokenScript], isHandsFree: Bool = true) async throws -> (app: AppState, hands: PlayingHands) {
        let hands = PlayingHands()
        let app = try await wisp(hands)
        ears.turns = turns
        app.connectShortcut()
        StubAPI.reset()
        StubAPI.script(["Off we go.\n@do reflex 60 \"Playing the number game\" order()\n", "You got to 40."].map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        app.ask("Play this game for me")
        try await eventually("it plays", within: 6) { hands.runner.isPlaying && !app.speaker.isSpeaking }
        if isHandsFree { app.startHandsFree() }
        return (app, hands)
    }

    private func endsAsEver(_ app: AppState, _ hands: PlayingHands, _ name: String) async throws {
        try await eventually(name, within: 10) { app.phase == .idle }
        XCTAssertEqual(hands.runner.end, .quiet, name)
        XCTAssertEqual(hands.runner.runs, 1, name)
        XCTAssertFalse(hands.runner.wasHeldUp, name)
        XCTAssertEqual(StubAPI.questions.count, 2, name)
        XCTAssertEqual(app.lastReply, "Off we go. You got to 40.", name)
        XCTAssertNil(app.stoppedLog, name)
    }

    func testAProgramComesToItsEndWhateverIsHeard() async throws {
        for sound in Self.sounds {
            let (app, hands) = try await playing(sound.turns)
            try await endsAsEver(app, hands, sound.name)
            app.endHandsFree()
            await app.shutdown()
        }
    }

    func testATaskComesToItsEndWhateverIsHeard() async throws {
        let steps = "Sure.\n" + (1 ... 8).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"There.\""
        for sound in Self.sounds {
            let noted = NotedHands()
            noted.slows = { if case .type = $0 { .milliseconds(400) } else { .zero } }
            StubAPI.reset()
            answer(steps)
            let app = try await wisp(noted)
            ears.turns = sound.turns
            app.connectShortcut()
            app.ask("Write it down")
            try await eventually("it writes") { app.isActing && noted.performed.count >= 1 }
            app.startHandsFree()
            var hasRested = false
            try await eventually(sound.name, within: 12) {
                hasRested = hasRested || app.hands.isResting
                return !app.isActing && app.phase == .idle
            }
            XCTAssertFalse(hasRested, sound.name)
            XCTAssertEqual(noted.performed.filter { $0.hasPrefix("type") }.count, 8, sound.name)
            XCTAssertEqual(StubAPI.questions.count, 1, sound.name)
            XCTAssertNil(app.stoppedLog, sound.name)
            app.endHandsFree()
            await app.shutdown()
        }
    }

    /// Whoever holds the keys means it, so the hands rest. But nothing was said, and then nothing has happened.
    func testAHoldWithNothingInItLosesNothing() async throws {
        for turn in [SpokenScript.silence, Self.heard("he is not sure", certainty: 0.3)] {
            let (app, hands) = try await playing([turn, turn], isHandsFree: false)
            keyboard.play([.hold([.control, .option])], on: app.gate.hotkey)
            XCTAssertTrue(app.hands.isResting)
            try await Task.sleep(for: .milliseconds(900))
            keyboard.play([.hold([])], on: app.gate.hotkey)
            try await eventually("it goes on", within: 4) { !app.hands.isResting && app.isActing }
            XCTAssertNil(app.notice, "and nothing is said about it")
            try await eventually("it ends", within: 10) { app.phase == .idle }
            XCTAssertEqual(hands.runner.end, .quiet)
            XCTAssertEqual(StubAPI.questions.count, 2)
            await app.shutdown()
        }
    }

    // MARK: - What is meant

    /// Read by itself, because in a loud room it is one word among many.
    func testAStopThatStandsOutStopsAtOnce() async throws {
        for (word, stops) in [("stop", true), ("top", false)] {
            var around = Self.heard("and then he said that it was " + word + " of the list", at: 200)
            around.tellsSettled = true
            around.timedWords = [.init("word", 1_500 ... 1_800)]
            var alone = Self.heard(word, certainty: 0.85)
            alone.tellsSettled = true
            let (app, hands) = try await playing([around, alone, .silence, .silence])
            if stops { try await eventually("it has stopped", within: 5) { !app.isActing && hands.runner.end == .stopped } } else { try await theEnd(within: 10) { app.phase == .idle } }
            XCTAssertEqual(hands.runner.end, stops ? .stopped : .quiet)
            app.endHandsFree()
            await app.shutdown()
        }
    }

    func testAClearStopStopsAtOnce() async throws {
        for words in ["stop", "Wisp stop"] {
            var script = Self.heard(words)
            script.tellsSettled = true
            let (app, hands) = try await playing([script])
            ears.script.tellsSettled = true
            try await eventually("the word is there", within: 4) { app.handsFree.turn.text == words }
            app.settled(on: words)
            try await eventually("it has stopped", within: 1) { !app.isActing && hands.runner.end == .stopped }
            XCTAssertTrue(app.isHandsFree)
            app.endHandsFree()
            await app.shutdown()
        }
    }

    /// Claude hears of it once the program is over, which nothing holds up.
    func testWordsForTheTaskWaitForTheProgram() async throws {
        let (app, hands) = try await playing([Self.heard("use the blue pen after that")])
        try await theEnd(within: 10) { app.phase == .idle }
        XCTAssertEqual(hands.runner.end, .quiet)
        XCTAssertFalse(hands.runner.wasHeldUp)
        XCTAssertTrue(try sent(1).prompt.contains("use the blue pen after that"))
        app.endHandsFree()
        await app.shutdown()
    }

    func testWordsAboutTheProgramEndIt() async throws {
        let (app, hands) = try await playing([Self.heard("click only the red tiles")])
        try await eventually("it has ended", within: 5) { hands.runner.end == .theySpoke }
        app.endHandsFree()
        app.cancel()
        await app.shutdown()
    }

    private func theEnd(within seconds: Double, _ isSo: () -> Bool) async throws { try await eventually("it ends", within: seconds, isSo) }
}

