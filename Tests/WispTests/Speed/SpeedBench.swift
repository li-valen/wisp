import os
import WispCore
import XCTest
@testable import Wisp

/// Times the way from letting go of the keys to the first spoken word, through the app's own code. The microphone, the
/// recognizer, the screen, Claude and the loudspeaker are stand-ins. `scripts/bench.sh` runs it; `swift test` skips it.
@MainActor
final class SpeedBench: PlanTestCase {
    /// Set by the script. `pause` is the time between the last word and letting go.
    private struct Plan {
        private static let environment = ProcessInfo.processInfo.environment
        let connection = environment["WISP_BENCH"].flatMap(ConnectionKind.init(rawValue:))
        let samples = number("SAMPLES", 1)
        let roundTrip = number("RTT", 0), uplink = number("UPLINK", 0)
        let pause = number("PAUSE", 500), screens = number("SCREENS", 1), hold = number("HOLD", 900)
        /// Assumed: how long the recognizer takes for its final text.
        let final = number("FINAL", 300)
        /// Assumed, for finding the displays and for each picture.
        let lookup = number("LOOKUP", 40), capture = number("CAPTURE", 40)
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
    private var api: MockAPI?

    func testQuestions() async throws {
        guard let connection = plan.connection, let output = plan.output else {
            throw XCTSkip("Run scripts/bench.sh")
        }
        let session = try startMocks(for: connection)
        defer { api?.stop() }
        let app = try makeApp(connection, session: session)
        app.getReady()
        try await Task.sleep(for: .seconds(1.5))
        var lines: [String] = []
        for sample in 0..<Int(plan.samples) {
            // The connection of an earlier question has usually been closed by the time of the next one.
            await session?.flush()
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
        let pressed = ContinuousClock.now
        app.beginListening()
        let pressTime = pressed.duration(to: .now)
        try await Task.sleep(until: pressed + .milliseconds(plan.hold))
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
            "bytes": Double(arrival.bytes), "press handler": pressTime / .milliseconds(1), "sample": Double(sample),
        ]) { $1 }
    }

    private func lastArrival() throws -> Arrival {
        guard let api else { return try XCTUnwrap(arrivals().last) }
        let last = try XCTUnwrap(api.questions.last)
        return Arrival(time: try XCTUnwrap(last["received"] as? Double), bytes: try XCTUnwrap(last["bytes"] as? Int))
    }

    // MARK: Stand-ins

    private func startMocks(for connection: ConnectionKind) throws -> URLSession? {
        try setMode("bench")
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        guard connection == .apiKey else { return nil }
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let api = try MockAPI(fixtures: fixtures, folder: folder, roundTrip: plan.roundTrip, uplink: plan.uplink)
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
        let note = noting()
        SilentSynthesizer.onFirstSound = { _ in note("first sound") }
        let voiceEnds = Duration.milliseconds(plan.hold - plan.pause)
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted),
            dictation: Dictation(ears: ScriptedEars(SpokenScript(voiceEnds: voiceEnds, finalLag: .milliseconds(plan.final)))),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: camera()
        ), defaults: defaults)
        app.onMilestone = { note($0.title) }
        return app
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
        let frames = (0..<Int(plan.screens)).map { CGRect(x: $0 * 1512, y: 0, width: 1512, height: 982) }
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
            displayFrames: { frames }, pointer: { CGPoint(x: 10, y: 10) }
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
        case .firstSpeech: "first words to voice"
        }
    }
}
