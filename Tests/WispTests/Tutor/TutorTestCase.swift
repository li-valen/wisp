import WispCanvas
import WispCore
import XCTest
@testable import Wisp

extension Tutor {
    var rungsLeft: Int { offer.left }
}

/// Whole questions with tutor mode, answered by a scripted stream. No window is opened.
@MainActor
class TutorTestCase: PlanTestCase {
    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [(text: String, at: ContinuousClock.Instant)] = []
        var all: [String] { lock.withLock { sentences.map(\.text) } }
        func first(after count: Int) -> ContinuousClock.Instant? { lock.withLock { sentences.dropFirst(count).first?.at } }
        func forget() { lock.withLock { sentences = [] } }
        func add(_ sentence: String) { lock.withLock { sentences += [(sentence, .now)] } }
    }

    /// Four rungs. Each has words, lines for the board and, from the second on, a mark that is too old to draw.
    static let rungs = [
        "@circle 400 300 80 40 \"Exercise 7\"\n@board math \"The kernel\"\n@math \"T(u) = 0\" \"$u$ is in it\"\nWhat does T do to a sum?\n",
        "@circle 10 20 30 40 \"Old place\"\n@math \"T(u + v) = T(u) + T(v)\" \"linearity decides\"\nLinearity splits the sum.\n",
        "@point 10 20 \"Old spot\"\n@math \"= 0 + 0\" \"both vanish\"\nEach half lands on zero.\n",
        "@math \"u + v \\in \\ker T\" \"closed under sums\"\nSo the sum stays inside.\nThat closes the proof.\n",
    ]
    static let words = [
        ["What does T do to a sum?"], ["Linearity splits the sum."], ["Each half lands on zero."], ["So the sum stays inside.", "That closes the proof."],
    ]
    static let ladder = rungs.joined(separator: "@hold\n")
    /// Things that only the later rungs say or draw.
    static let secrets = ["inear", "splits", "vanish", "half", "zero", "closed", "stays", "proof", "Old", "+", "hold"]

    let heard = Heard()
    var places: [CGPoint] = []
    /// The window in front, and how much later it is than it really is.
    var window: CGWindowID? = 7
    var later: Duration = .zero

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] in heard.add($0) }
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        try await super.tearDown()
    }

    func settings() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
    }

    func app(isTutoring: Bool = true, hearing script: SpokenScript = SpokenScript(), clipboard: Clipboard? = nil) throws -> AppState {
        let defaults = try settings()
        if isTutoring { defaults.set(true, forKey: "hintsFirst") }
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }
            ),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }),
            tutor: Tutor(window: { [weak self] in self?.window }, now: { [weak self] in .now + (self?.later ?? .zero) }),
            clipboard: clipboard ?? Clipboard(write: { _ in true })
        ), defaults: defaults)
        app.onPoint = { [weak self] in self?.places += [$0] }
        return app
    }

    func pieces(_ text: String, of length: Int) -> [String] {
        stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
    }

    /// Asks Claude and waits until the answer was told.
    func ask(_ app: AppState, _ question: String) async throws {
        let before = StubAPI.questions.count
        app.ask(question)
        try await quiet(app) { StubAPI.questions.count > before }
    }

    /// Asks for the exercise. The nudge is here at once, and the rest comes in pieces, the seconds of `pace` apart.
    func askSlowly(_ app: AppState, _ rest: [String], pace: TimeInterval = 0.05) async throws {
        (StubAPI.answer, StubAPI.pace) = ([Self.rungs[0] + "@hold\n"] + rest, pace)
        app.ask("How do I do exercise 7?")
        try await eventually("the nudge was spoken") { heard.all == Self.words[0] }
    }

    /// Says something that Wisp answers by itself, and returns what was then spoken.
    @discardableResult
    func say(_ app: AppState, _ sentence: String) async throws -> [String] {
        let before = heard.all.count
        app.ask(sentence)
        XCTAssertNotEqual(app.phase, .thinking, "\(sentence): there is nothing to wait for")
        try await quiet(app) { heard.all.count > before }
        return Array(heard.all.dropFirst(before))
    }

    func quiet(_ app: AppState, _ isDone: () -> Bool = { true }) async throws {
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && isDone()
        }
    }

    /// The text of the newest question, and the system prompt that went with it.
    func request() throws -> (system: String, texts: [String]) {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let blocks = try XCTUnwrap(body["messages"] as? [[String: Any]]).flatMap { message -> [[String: Any]] in
            message["content"] as? [[String: Any]] ?? [["type": "text", "text": message["content"] as? String ?? ""]]
        }
        let system = body["system"] as? String ?? (body["system"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        return (system ?? "", blocks.compactMap { $0["text"] as? String })
    }
}
