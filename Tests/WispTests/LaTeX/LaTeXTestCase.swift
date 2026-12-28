import AppKit
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Whole questions about LaTeX with a scripted Claude. The pasteboard is one of the test's own, never the user's.
@MainActor
class LaTeXTestCase: PlanTestCase {
    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    static let before = "what was there before"
    static let derivation = """
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    Send the sum through.
    @math "= 0 + 0" "both in $\\ker T$"
    Both are zero.
    """
    static let copied = #"""
    \begin{align*}
      T(u + v) &= T(u) + T(v) && \text{$T$ is linear} \\
      &= 0 + 0 && \text{both in $\ker T$}
    \end{align*}
    """#
    static let diagram = "@board diagram \"One map\"\n@obj a 1 1 \"A\"\n@obj b 1 2 \"B\"\n@map a b \"f\""
    static let copiedDiagram = "% Needs \\usepackage{tikz-cd}\n\\begin{tikzcd}\n  A \\arrow[r, \"f\"] & B\n\\end{tikzcd}"
    static let flow = "@board flow \"Login\"\n@node a \"Sign in\" start"

    let heard = Heard()
    /// Made when it is needed: there is an instance for every test in every process, and macOS drops pasteboards when there are too many.
    private(set) lazy var pasteboard = NSPasteboard.withUniqueName()
    /// Where the mouse pointer is.
    var pointer = CGPoint(x: 700, y: 500)

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] in heard.add($0) }
        // macOS refuses a write now and then while several suites run on this Mac.
        try await eventually("the pasteboard took it") {
            pasteboard.clearContents()
            return pasteboard.setString(Self.before, forType: .string)
        }
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        pasteboard.releaseGlobally()
        try await super.tearDown()
    }

    /// On a busy Mac the pasteboard sometimes answers with nothing although something is there, so it is asked more than once.
    var pasted: String? {
        for _ in 0 ..< 5 {
            if let text = pasteboard.string(forType: .string) { return text }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return nil
    }

    func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    /// `script` is what the microphone hears. Without a screen permission no question can reach Claude.
    func app(hearing script: SpokenScript = SpokenScript(), canSee: Bool = true, clipboard: Clipboard? = nil) throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let reader = PermissionReader(screen: { canSee }, microphone: { true }, speech: { true }, accessibility: { true })
        return AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: reader), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { [weak self] in self?.pointer ?? .zero }), clipboard: clipboard ?? Clipboard(pasteboard)
        ), defaults: defaults)
    }

    /// Puts a board up without asking anything.
    func open(_ stream: String, on app: AppState) {
        _ = app.drawings.begin(question: "", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: stream) + app.drawings.finish()
    }

    func ask(_ app: AppState, _ question: String) async throws {
        let before = heard.all.count
        app.ask(question)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && heard.all.count > before
        }
    }

    /// The text of the newest question.
    func asked() throws -> String {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let last = try XCTUnwrap((body["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]])
        return try XCTUnwrap(last.last?["text"] as? String)
    }
}
