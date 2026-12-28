import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with a made-up Mac: nothing is really clicked, typed or opened, no window opens, and nobody is asked for real.
@MainActor
class HandsTestCase: PlanTestCase {
    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    static let answerToSend = "@do click e1\n@do done \"Sent.\""
    let heard = Heard()
    /// What the person was asked before a risky step, and what they say.
    var questions: [String] = []
    var saysYes = false
    /// Called while the question is open.
    var onAsked: () -> Void = {}
    var pointer = CGPoint(x: 700, y: 500)
    var isBrowserInFront = false
    /// Which apps are browsers and which are not, by their process. For all others what is in front decides.
    var browsers: [pid_t: Bool] = [:]
    /// The window of an app that lies on top, if a test says so.
    var frontWindow: (pid_t) -> FrontWindow.Seen? = { _ in nil }
    /// The numbers of the windows that a picture can be taken of alone.
    var picturedWindows: Set<Int> = []
    /// Nil for one that leads nowhere.
    var door: Door?
    var shortcutKeys = Keyboard.mac
    private(set) var places: [CGPoint] = []

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] in heard.add($0) }
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        try await super.tearDown()
    }

    func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    func app(
        _ hands: NotedHands, tools: (@MainActor () throws -> HandsTools)? = nil, hearing script: SpokenScript = SpokenScript(),
        clipboard: Clipboard? = nil, cues: (any CuePlaying)? = nil, pages: any PageReading = NoPages(), asking: (@MainActor () async -> Bool)? = nil
    ) throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { [weak self] in TwoDisplays.shots(windows: self?.picturedWindows ?? []) }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { [weak self] in self?.pointer ?? .zero }
            ),
            cues: cues ?? SoundCues(), drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), tutor: Tutor(window: { 7 }),
            clipboard: clipboard ?? Clipboard(write: { _ in true }), door: door ?? Door(), keyboard: shortcutKeys, hands: tools ?? { hands.tools }, pages: pages,
            isBrowser: { [weak self] app in app.flatMap { self?.browsers[$0] } ?? self?.isBrowserInFront ?? false },
            frontWindow: { [weak self] in self?.frontWindow($0) },
            confirmRisk: { [weak self] question, show in
                self?.questions += [question.text]
                self?.onAsked()
                if question.isCovered { await show() }
                if let asking { return await asking() }
                return self?.saysYes ?? false
            }
        ), defaults: defaults)
        app.onPoint = { [weak self] in self?.places += [$0] }
        return app
    }

    /// What Claude writes, one reply for each question, in small pieces. "@do" gets the ending of this launch, as in Claude's instructions.
    func answer(_ replies: String..., piece length: Int = 7) {
        for reply in replies { XCTAssertFalse(reply.contains(StepMark.ofThisLaunch.text)) }
        scripts += replies.map { reply in
            let text = Array(reply.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " "))
            return stride(from: 0, to: text.count, by: length).map { String(text[$0..<min($0 + length, text.count)]) }
        }
        StubAPI.script(scripts)
    }

    private var scripts: [[String]] = []

    func finish(_ app: AppState, _ what: String = "it was answered") async throws {
        try await eventually(what, within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    func ask(_ app: AppState, _ question: String) async throws {
        app.ask(question)
        try await finish(app)
    }

    // MARK: What Claude got

    struct Sent {
        let system: String
        let model: String
        /// The messages before the newest one, as text.
        let earlier: [String]
        /// The text after the pictures, and how many pictures there were.
        let prompt: String
        let labels: [String]
    }

    func sent(_ index: Int) throws -> Sent {
        let request = try XCTUnwrap(StubAPI.questions.indices.contains(index) ? StubAPI.questions[index] : nil, "question \(index)")
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let texts = (messages.last?["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        return Sent(
            system: (body["system"] as? [[String: Any]])?.first?["text"] as? String ?? "", model: body["model"] as? String ?? "",
            earlier: messages.dropLast().compactMap { $0["content"] as? String }, prompt: texts.last ?? "", labels: texts.dropLast()
        )
    }
}

/// Notes the sounds, and plays none.
@MainActor
final class NotedCues: CuePlaying {
    private(set) var played: [Cue] = []
    func play(_ cue: Cue) { played += [cue] }
}
