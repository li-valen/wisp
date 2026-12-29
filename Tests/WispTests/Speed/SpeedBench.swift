import HeadStartCore
import LiveWatchFakes
import os
import WispCore
import XCTest
@testable import Wisp

/// Times the way from letting go of the keys to the first thing to see and the first spoken word, through the app's own code. The microphone, the
/// recognizer, the screen, Claude and the loudspeaker are stand-ins. `scripts/bench.sh` runs it; `swift test` skips it.
@MainActor
final class SpeedBench: PlanTestCase {
    /// Set by the script. `pause` is the time between the last word and letting go.
    private struct Plan {
        private static let environment = ProcessInfo.processInfo.environment
        let connection = environment["WISP_BENCH"].flatMap(ConnectionKind.init(rawValue:))
        let samples = number("SAMPLES", 1), firstReply = Int(number("FIRST_REPLY", 0))
        let roundTrip = number("RTT", 0), uplink = number("UPLINK", 0)
        let pause = number("PAUSE", 500), screens = number("SCREENS", 1), hold = number("HOLD", 1500)
        /// Assumed: how long the recognizer takes for its final text, how loud the voice and the room are, and how late the
        /// microphone is.
        let final = number("FINAL", 300), voice = number("VOICE", -26), room = number("ROOM", -55), microphone = number("MIC", 30)
        /// Assumed, for finding the displays and for each picture.
        let lookup = number("LOOKUP", 40), capture = number("CAPTURE", 40)
        /// Assumed: how long the natural voice takes to make 100 letters of speech. Below zero, the macOS voice speaks.
        let making = number("MAKING", -1), hasHints = number("HINTS", 0) > 0
        /// Assumed: how long it takes to read the controls of the window in front, of which there are as many as a list holds.
        let list = number("LIST", 60)
        /// Assumed: how long it takes to read the words on a picture. A mark on words waits for that and for its sentence.
        let reading = number("READING", 300)
        /// Whether the switch "Head start" is on. Off is Wisp as it was before there was one.
        let hasHeadStart = number("HEADSTART", 1) > 0
        let output = environment["WISP_BENCH_OUT"]

        private static func number(_ name: String, _ standard: Double) -> Double {
            environment["WISP_BENCH_" + name].flatMap(Double.init) ?? standard
        }
    }

    private struct Timings: Sendable {
        var marks: [String: Double] = [:]
    }

    private let plan = Plan()
    private let timings = OSAllocatedUnfairLock(initialState: Timings())
    private let ears = ScriptedEars()
    private var api: MockAPI?
    private var rig: VoiceRig?

    func testQuestions() async throws {
        guard let connection = plan.connection, let output = plan.output else {
            throw XCTSkip("Run scripts/bench.sh")
        }
        let session = try startMocks(for: connection)
        defer { api?.stop() }
        if plan.making >= 0 { rig = try await naturalVoice() }
        defer { rig?.remove() }
        let app = try makeApp(connection, session: session)
        app.getReady()
        try await Task.sleep(for: .seconds(1.5))
        var lines: [String] = []
        for sample in 0..<Int(plan.samples) {
            let line = try await ask(app, sample: sample)
            lines += [String(decoding: try JSONSerialization.data(withJSONObject: line, options: .sortedKeys), as: UTF8.self)]
        }
        await app.shutdown()
        try append(lines, to: output)
    }

    // MARK: One question

    /// Milliseconds after the keys were let go, by stage.
    private func ask(_ app: AppState, sample: Int) async throws -> [String: Double] {
        timings.withLock { $0 = Timings() }
        let earlyOnes = app.headStart.record.right
        // Sound arrives in pieces of 100 ms, so where in a piece the keys go up matters. This tries all of it.
        let hold = plan.hold + Double((plan.firstReply + sample) * 37 % 100)
        ears.script = SpokenScript(
            voiceEnds: .milliseconds(hold - plan.pause), finalLag: .milliseconds(plan.final),
            voice: plan.voice, room: plan.room, microphoneDelay: .milliseconds(plan.microphone)
        )
        let pressed = ContinuousClock.now
        app.beginListening()
        let pressTime = pressed.duration(to: .now)
        try await Task.sleep(until: pressed + .milliseconds(hold))
        XCTAssertEqual(app.phase, .listening)
        let released = Date.now.timeIntervalSince1970
        app.finishListening()
        try await eventually("the answer ended", within: 20) {
            if case .failed(let reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
        let arrival = try lastArrival()
        let stages = timings.withLock { $0.marks }.merging(["request received": arrival.time]) { $1 }
        return stages.mapValues { ($0 - released) * 1000 }.merging([
            "early": Double(app.headStart.record.right - earlyOnes), "bytes": Double(arrival.bytes), "press handler": pressTime / .milliseconds(1), "sample": Double(sample),
        ]) { $1 }
    }

    private func lastArrival() throws -> Arrival {
        guard let api else { return try XCTUnwrap(arrivals().last) }
        let last = try XCTUnwrap(api.questions.last)
        return Arrival(time: try XCTUnwrap(last["received"] as? Double), bytes: try XCTUnwrap(last["bytes"] as? Int))
    }

    // MARK: Stand-ins

    private func startMocks(for connection: ConnectionKind) throws -> URLSession? {
        try setMode("bench", to: "\(plan.firstReply)")
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        guard connection == .apiKey else { return nil }
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let api = try MockAPI(
            fixtures: fixtures, folder: folder, roundTrip: plan.roundTrip, uplink: plan.uplink, firstReply: plan.firstReply
        )
        self.api = api
        return api.session()
    }

    private func makeApp(_ kind: ConnectionKind, session: URLSession?) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-bench" }, save: { _ in }, delete: {}),
            client: session.map(ClaudeClient.init(session:)) ?? ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(kind)
        defaults.set(plan.hasHints, forKey: Switch.hintsFirst.rawValue)
        defaults.set(plan.hasHeadStart, forKey: Switch.headStart.rawValue)
        let note = noting()
        SilentSynthesizer.onFirstSound = { _ in note("first sound") }
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted),
            dictation: Dictation(ears: ears),
            speaker: Speaker(natural: rig?.natural, makeSynthesizer: { SilentSynthesizer() }),
            camera: camera(), drawings: drawings(),
            early: EarlyMac(mark: { ScreenMark(front: "1", displays: [], pointer: .zero, inputs: 0) }), hands: { [plan] in NotedHands(readTime: .milliseconds(plan.list), controls: 80).tools }
        ), defaults: defaults)
        app.overlay = PacedCompanion(beside: Self.pointer, on: Self.screen)
        app.permissions.pictureAttempted(isAllowed: true)  // macOS has asked its question before the first picture
        // The stand-in for the macOS voice says itself when there is sound, which is later than what macOS reports.
        let hasNatural = rig != nil
        app.onMilestone = { if $0 != .firstSound || hasNatural { note($0.title) } }
        return app
    }

    private static let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), pointer = CGPoint(x: 10, y: 10)

    /// With the words of the one reply that marks some.
    private func drawings() -> Drawings {
        let wait = plan.reading / 1000, words = "The build failed because a closing brace is missing on line 42".split(separator: " ")
        let line = words.enumerated().map { ReadWord(String($1), CGRect(x: 300 + 75 * CGFloat($0), y: 642, width: 68, height: 18)) }
        return Drawings(displays: { [Display(frame: Self.screen, visibleFrame: Self.screen)] }, pointer: { Self.pointer }) { picture in
            Thread.sleep(forTimeInterval: wait)
            return ReadPage(size: CGSize(width: picture.size.width, height: picture.size.height), lines: [line])
        }
    }

    /// It makes a piece as a whole before it is heard, like the real one, so a longer first piece is heard later.
    private func naturalVoice() async throws -> VoiceRig {
        let rig = try await VoiceRig.ready()
        rig.voice.take(.milliseconds(plan.making / 100))
        rig.output.endsAtOnce = true
        return rig
    }

    /// Notes when something happened for the first time in this question.
    private func noting() -> @Sendable (String) -> Void {
        { [timings] name in
            let now = Date.now.timeIntervalSince1970
            timings.withLock { $0.marks[name] = $0.marks[name] ?? now }
        }
    }

    private func camera() -> Camera {
        let picture = SyntheticScreen.picture()
        let capture = Duration.milliseconds(plan.capture)
        let frames = (0..<Int(plan.screens)).map { Self.screen.offsetBy(dx: CGFloat($0) * Self.screen.width, dy: 0) }
        let shots = frames.map { frame in
            Shot(displayFrame: frame, hidesWisp: true) {
                try await Task.sleep(for: capture)
                return picture
            }
        }
        let lookup = Duration.milliseconds(plan.lookup)
        return Camera(
            find: {
                try await Task.sleep(for: lookup)
                return shots
            },
            displayFrames: { frames }, pointer: { Self.pointer },
            feed: { FakeFeed() }  // there, as in the app, and never asked: no question here acts
        )
    }

    private func append(_ lines: [String], to path: String) throws {
        let file = URL(filePath: path)
        let earlier = FileManager.default.fileExists(atPath: path) ? try Data(contentsOf: file) : Data()
        try (earlier + Data((lines.joined(separator: "\n") + "\n").utf8)).write(to: file)
    }
}

private extension Milestone {
    var title: String {
        switch self {
        case .released: "released"
        case .transcript: "transcript ready"
        case .pictures: "pictures encoded"
        case .asked: "handed over"
        case .firstText: "first text"
        case .firstInk: "first ink"
        case .firstSpeech: "first words to voice"
        case .firstSound: "first sound"
        }
    }
}
