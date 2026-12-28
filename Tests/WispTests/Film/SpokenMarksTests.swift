import AVFoundation
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Takes its time for every sentence, and makes no sound.
final class SlowSynthesizer: AVSpeechSynthesizer, @unchecked Sendable {
    var length: TimeInterval = 0.5

    override func speak(_ utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        let end = lock.withLock {
            ends = max(ends, .now()) + length
            return ends
        }
        DispatchQueue.main.asyncAfter(deadline: end) { self.delegate?.speechSynthesizer?(self, didFinish: utterance) }
    }

    override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {}
    override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }

    private let lock = NSLock()
    private var ends = DispatchTime.now()
}

/// Whole questions: what is marked while each sentence is said. Claude and every sense are made up, and no window is opened.
@MainActor
final class SpokenMarksTests: PlanTestCase {
    private static let answer = """
    @circle 80 60 320 30 "tides"
    It's an article about the sea.
    @box 900 180 420 260 "tide table"
    And here are the tides of today.
    That is all of it.
    """

    override func setUp() async throws { StubAPI.reset() }
    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    private func app(length: TimeInterval) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}), client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars()),
            speaker: Speaker(makeSynthesizer: {
                let voice = SlowSynthesizer()
                voice.length = length
                return voice
            }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        ), defaults: defaults)
    }

    private func seen(_ app: AppState) -> [Int] { app.drawings.screens.first?.seen.sorted() ?? [] }

    func testEachMarkStandsWhileItsSentenceIsSaid() async throws {
        StubAPI.answer = [Self.answer]
        let app = try app(length: 1.5)
        var looks: [(place: Int, seen: [Int])] = []
        app.ask("What's on this page?")
        try await eventually("it is over", within: 25) {
            if app.phase == .speaking, looks.last.map({ $0.place != app.speaker.place || $0.seen != self.seen(app) }) ?? true { looks += [(app.speaker.place, self.seen(app))] }
            return app.phase == .idle
        }
        let first = "It's an article about the sea.".letterCount, second = first + "And here are the tides of today.".letterCount
        for look in looks {
            // A look can fall between the voice and the companion, which looks 25 times a second.
            if look.seen == [1] { XCTAssertGreaterThanOrEqual(look.place, first) }
            if look.seen == [0] { XCTAssertLessThan(look.place, second) }
            XCTAssertLessThanOrEqual(look.seen.count, 1, "One at a time")
        }
        XCTAssertTrue(looks.contains { $0.seen == [0] && $0.place == first - 1 }, "\(looks)")
        XCTAssertTrue(looks.contains { $0.seen == [1] && $0.place == second - 1 }, "\(looks)")
        XCTAssertEqual(seen(app), [1], "The last one stays")
        await app.shutdown()
    }

    func testTheFirstMarkComesBeforeTheFirstWordIsOver() async throws {
        StubAPI.answer = ["@circle 900 180 40 20 \"Share\"\n", "Up here you find it."]
        let app = try app(length: 1.5)
        app.ask("Where is Share?")
        try await eventually("it is marked") { self.seen(app) == [0] }
        XCTAssertLessThan(app.speaker.place, "Up here you find it.".letterCount)
        try await eventually("it is over", within: 20) { app.phase == .idle }
        XCTAssertEqual(seen(app), [0])
        await app.shutdown()
    }

    func testWhatWasNotSaidIsNeverMarked() async throws {
        StubAPI.answer = [Self.answer]
        let app = try app(length: 2)
        app.ask("What's on this page?")
        try await eventually("it talks") { app.phase == .speaking && self.seen(app) == [0] && app.drawings.screens.first?.marks.count == 2 }
        app.cancel()
        XCTAssertFalse(app.drawings.screens.hasMarks)
        XCTAssertNil(app.drawings.following)
        await app.shutdown()
    }

    /// The person begins to talk in the middle. What was marked until then is still there, and nothing more comes.
    func testAnInterruptedAnswerKeepsWhatWasMarked() async throws {
        StubAPI.answer = [Self.answer]
        let app = try app(length: 2)
        app.ask("What's on this page?")
        try await eventually("it talks") { app.phase == .speaking && self.seen(app) == [0] && app.drawings.screens.first?.marks.count == 2 }
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(seen(app), [0])
        XCTAssertTrue(app.drawings.keepMarks())
        XCTAssertEqual(app.drawings.keeper.kept.map { $0.screen.shown.count }, [1])
        app.cancel()
        await app.shutdown()
    }

    private final class Companion: PenCompanion {
        var limits: [Double] = [], returns = 0
        func hurry(within limit: Double) { limits += [limit] }
        func returnHome() { returns += 1 }
    }

    /// Without this it draws on at its old speed while the ink hurries, and stands beside a mark that nobody can see. Every app has to do both.
    func testTheCompanionHurriesWithItsLineAndLeavesACoveredMark() async throws {
        let app = try app(length: 1), companion = Companion()
        for closure in [app.drawings.onHurry == nil, app.drawings.onCovered == nil, app.drawings.voice == nil, app.drawings.given == nil] { XCTAssertFalse(closure) }
        app.connectPen { companion }
        app.drawings.onHurry?(0.2)
        app.drawings.onCovered?()
        XCTAssertEqual(companion.limits, [0.2])
        XCTAssertEqual(companion.returns, 1)
        await app.shutdown()
    }

    /// "Hints first is off." comes from Wisp and not from Claude, and every mark used to come one sentence too early after it.
    func testMarksAfterANoticeComeWithTheirOwnSentence() async throws {
        StubAPI.answer = [Self.answer]
        let app = try app(length: 1.2)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        app.ask("just give me the answers")
        let first = "It's an article about the sea.".letterCount, before = "Hints first is off.".letterCount
        try await eventually("the first one", within: 20) { self.seen(app) == [0] }
        XCTAssertGreaterThanOrEqual(app.speaker.place, before)
        try await eventually("the second one", within: 20) { self.seen(app) == [1] }
        XCTAssertGreaterThanOrEqual(app.speaker.place, before + first)
        app.cancel()
        await app.shutdown()
    }

    func testThePlaceOfTheVoice() async throws {
        let speaker = Speaker(makeSynthesizer: {
            let voice = SlowSynthesizer()
            voice.length = 0.3
            return voice
        })
        XCTAssertEqual(speaker.place, 0)
        for sentence in ["One two.", "Three, four.", "Five."] { speaker.enqueue(sentence) }
        XCTAssertEqual(speaker.place, 5, "It says the sixth letter last, counted from none")
        try await eventually("the second") { speaker.place == 14 }
        try await eventually("the third") { speaker.place == 18 }
        try await eventually("all of it was heard") { speaker.place == 19 }
        speaker.stop()
        XCTAssertEqual(speaker.place, 0)
        speaker.shutdown()
    }

    /// With the sound off, the same letters count: a mark comes with the slip that its words are on.
    func testThePlaceWhileItIsRead() async throws {
        let speaker = Speaker(makeSynthesizer: { SlowSynthesizer() }), clock = ManualClock()
        speaker.hearing = Hearing { true }
        speaker.paper.clock = clock
        speaker.hearing.lookAhead(isNew: true)
        try await eventually("it knows") { !speaker.hearing.isPossible }
        let long = "That number is the total of all the weeks above it, and it is larger than the one from the same month a year ago, which was the largest one until then."
        let pieces = SlipText.pieces(of: long).map(\.words.letterCount)
        XCTAssertGreaterThan(pieces.count, 1)
        for sentence in ["One two.", long, "Five."] { speaker.enqueue(sentence) }
        XCTAssertEqual(speaker.given, 6 + long.letterCount + 4)
        var places: [Int] = []
        for _ in 0 ... pieces.count + 1 {
            places += [speaker.place]
            try await eventually("somebody reads") { clock.sleeping == 1 }
            clock.advance(by: .seconds(12))
            try await eventually("the next slip") { speaker.place != places.last }
        }
        let ends = pieces.reduce(into: [6]) { $0 += [($0.last ?? 0) + $1] }
        XCTAssertEqual(places, ends.map { $0 - 1 } + [speaker.given - 1])
        XCTAssertEqual(speaker.place, speaker.given, "All of it was read")
        speaker.stop()
        XCTAssertEqual([speaker.place, speaker.given], [0, 0])
        speaker.shutdown()
    }
}
