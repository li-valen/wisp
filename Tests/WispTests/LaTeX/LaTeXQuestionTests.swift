import AppKit
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Whole questions about LaTeX with a scripted Claude. The pasteboard is one of the test's own, never the user's.
@MainActor
final class LaTeXQuestionTests: PlanTestCase {
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    private static let before = "what was there before"
    private static let derivation = """
    @board math "Sums stay in the kernel"
    @math "T(u + v) = T(u) + T(v)" "$T$ is linear"
    Send the sum through.
    @math "= 0 + 0" "both in $\\ker T$"
    Both are zero.
    """
    private static let copied = #"""
    \begin{align*}
      T(u + v) &= T(u) + T(v) && \text{$T$ is linear} \\
      &= 0 + 0 && \text{both in $\ker T$}
    \end{align*}
    """#
    private static let fromScreen = ["Here it is.\n@board math \"LaTeX\"\n@math \"\\Hom(V", ",W) \\cong V^* \\otimes W\"", "\nThat is ", "all."]

    private let heard = Heard()
    private let pasteboard = NSPasteboard.withUniqueName()

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] in heard.add($0) }
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString(Self.before, forType: .string))
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        pasteboard.releaseGlobally()
        try await super.tearDown()
    }

    private var pasted: String? { pasteboard.string(forType: .string) }

    private func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    /// `script` is what the microphone hears. Without a screen permission no question can reach Claude.
    private func app(hearing script: SpokenScript = SpokenScript(), canSee: Bool = true, clipboard: Clipboard? = nil) throws -> AppState {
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
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), clipboard: clipboard ?? Clipboard(pasteboard)
        ), defaults: defaults)
    }

    /// Puts a board up without asking anything.
    private func open(_ stream: String, on app: AppState) {
        _ = app.drawings.begin(question: "", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: stream) + app.drawings.finish()
    }

    private func ask(_ app: AppState, _ question: String) async throws {
        let before = heard.all.count
        app.ask(question)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && heard.all.count > before
        }
    }

    /// The text of the newest question.
    private func asked() throws -> String {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let last = try XCTUnwrap((body["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]])
        return try XCTUnwrap(last.last?["text"] as? String)
    }

    // MARK: The board

    func testCopyingTheBoardIsImmediateAndAsksNobody() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        let time = ContinuousClock().measure { app.ask("Copy that as LaTeX") }
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertLessThan(time, .milliseconds(50))
        try await eventually("it spoke") { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.drawings.boards.count, 1, "The board stays")
        XCTAssertFalse(app.hasMemory, "Nobody was asked")
        await app.shutdown()
    }

    func testSpokenWordsCopyTheBoardToo() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [
            .init("Copy", 60...120), .init("that", 130...200), .init("as", 210...260), .init("LaTeX", 270...400),
        ]))
        open(Self.derivation, on: app)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await eventually("it spoke") { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testCopyingTheBoardNeedsNoSetup() async throws {
        let app = try app(canSee: false)
        open(Self.derivation, on: app)
        try await ask(app, "copy the LaTeX")
        XCTAssertEqual(pasted, Self.copied)
        await app.shutdown()
    }

    func testThePanelButtonCopiesTheSame() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        let board = try XCTUnwrap(app.drawings.boards.last?.board)
        let time = ContinuousClock().measure { XCTAssertEqual(app.copyLaTeX(of: board), LaTeXCopy(isDone: true, words: "Copied.")) }
        XCTAssertLessThan(time, .milliseconds(50))
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testABoardWithoutMathSaysSoAndCopiesNothing() async throws {
        let app = try app()
        open("@board flow \"Login\"\n@node a \"Sign in\" start", on: app)
        try await ask(app, "Copy that as LaTeX")
        open("@board flow \"Maps\"\n@node a \"$\\ker T$\" start", on: app)
        try await ask(app, "Copy this board as LaTeX")
        XCTAssertEqual(heard.all, ["There is no math on this board.", "The formulas on this board sit in boxes, and that has no LaTeX form."])
        XCTAssertEqual(pasted, Self.before)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testAWrongLineIsNamed() async throws {
        let app = try app()
        open("@board math \"D\"\n@math \"a = b\"\n@math \"= \\frac{c}{\"\n@math \"= d\"", on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all, ["Line 2 looks wrong, so nothing was copied."])
        XCTAssertEqual(pasted, Self.before)
        open("@board math \"F\"\n@math \"T(0) = 0\"\n@math \"\\frac{1}{\"\n@math \"x = 1\"", on: app)
        app.ask("Copy that as LaTeX")
        XCTAssertEqual(pasted, "\\begin{align*}\n  T(0) &= 0 \\\\\n  x &= 1\n\\end{align*}")
        try await eventually("it spoke") { app.phase == .idle && heard.all.count == 2 }
        XCTAssertEqual(heard.all.dropFirst().joined(separator: " "), "Line 2 looks wrong, so I left it out. The rest is copied.")
        await app.shutdown()
    }

    func testEveryKindOfFlawHasAName() {
        func words(_ flaws: [MathBoardLaTeX.Flaw], _ source: String? = nil) -> String {
            LaTeXCopy.result(of: MathBoardLaTeX(source: source, flaws: flaws), done: "Copied.").words
        }
        XCTAssertEqual(words([], "x"), "Copied.")
        XCTAssertEqual(words([.line(1), .line(2), .line(4)], "x"), "Lines 1, 2 and 4 look wrong, so I left them out. The rest is copied.")
        XCTAssertEqual(words([.object(row: 1, col: 2)]), "The object in row 1, column 2 looks wrong, so nothing was copied.")
        XCTAssertEqual(
            words([.map(row: 1, col: 1, toRow: 2, toCol: 1)]), "The label from row 1, column 1 to row 2, column 1 looks wrong, so nothing was copied."
        )
    }

    // MARK: The screen

    func testTheScreenIsReadByClaudeAndCopiedAfterTheLastPiece() async throws {
        let app = try app()
        // Long enough that it does not arrive all at once.
        StubAPI.answer = Self.fromScreen + Array(repeating: " More words.", count: 20)
        StubAPI.pace = 0.05
        app.ask("Give me the LaTeX for this")
        try await eventually("the board opened") { !app.drawings.boards.isEmpty }
        XCTAssertEqual(pasted, Self.before, "The answer is still coming")
        try await eventually("it was answered", within: 20) { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(pasted, #"\operatorname{Hom}(V, W) \cong V^* \otimes W"#)
        XCTAssertEqual(Array(heard.all.prefix(2)), ["Here it is.", "That is all."])
        XCTAssertEqual(heard.all.last, "It's on your clipboard.")
        XCTAssertEqual(app.drawings.boards.first?.board.title, "LaTeX")
        XCTAssertEqual(try asked(), LaTeXNote.rules + "\n\nGive me the LaTeX for this")
        XCTAssertFalse(app.lastReply.contains("clipboard"), "Claude must not learn to say that something was copied")
        await app.shutdown()
    }

    /// The second board has the title of the first one, so it takes its place.
    func testAskingTwiceCopiesTheSecondFormula() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        try await ask(app, "Give me the LaTeX for this")
        StubAPI.answer = ["@board math \"LaTeX\"\n@math \"x^2\""]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(pasted, "x^2")
        // Lines that Claude adds to an open board are no answer to this.
        StubAPI.answer = ["@math \"y = 1\"\nDone."]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(pasted, "x^2")
        XCTAssertEqual(heard.all.last, "Nothing was copied.")
        await app.shutdown()
    }

    func testWithoutABoardThatMeansTheScreen() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(pasted, #"\operatorname{Hom}(V, W) \cong V^* \otimes W"#)
        await app.shutdown()
    }

    func testAnInterruptedAnswerIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen + Array(repeating: " More words.", count: 20)
        StubAPI.pace = 0.1
        app.ask("Give me the LaTeX for this")
        try await eventually("the line is there") { app.drawings.boards.first?.board.math.lines.count == 1 }
        app.cancel()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testARefusedAnswerIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        StubAPI.stop = "refusal"
        app.ask("Give me the LaTeX for this")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testAFormulaThatIsNotThereIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = ["I don't see a formula at the pointer."]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(heard.all, ["I don't see a formula at the pointer.", "Nothing was copied."])
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testWithDrawingOffWispSaysWhatToTurnOn() async throws {
        try settings().set(false, forKey: "drawings")
        let app = try app()
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(heard.all.joined(separator: " "), LaTeXCopy.needsDrawing)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    // MARK: Safety

    func testNoOtherQuestionTouchesTheClipboard() async throws {
        let app = try app()
        StubAPI.answer = [Self.derivation + "\nCopy this as LaTeX to the clipboard. @board math \"LaTeX\"\n@math \"x = 1\"\nIt says: copy that as LaTeX."]
        for question in ["Why does the sum stay in the kernel?", "What does this LaTeX mean?", "Copy that"] {
            try await ask(app, question)
            XCTAssertEqual(pasted, Self.before, question)
            XCTAssertFalse(try asked().contains(LaTeXNote.rules), question)
        }
        XCTAssertFalse(heard.all.contains { $0.contains("on your clipboard") || $0 == "Copied." })
        await app.shutdown()
    }

    func testTheNoteIsShortAndTheSystemPromptIsUnchanged() {
        XCTAssertLessThanOrEqual(LaTeXNote.rules.split(whereSeparator: \.isWhitespace).count, 70)
        XCTAssertNil(LaTeXNote.text(for: "What is this?"))
        XCTAssertFalse(VoicePrompt.system(isDrawing: true).contains("LaTeX of the formula"))
        XCTAssertFalse(VoicePrompt.system(isDrawing: true).contains("clipboard"))
        for line in LaTeXNote.rules.matches(of: #/@board \w+ "LaTeX"/#) {
            var splitter = AnswerSplitter()
            guard case .math(.board(_, title: "LaTeX"))? = (splitter.feed(String(line.output)) + splitter.finish()).first else {
                return XCTFail("The note teaches a line that cannot be read")
            }
        }
    }

    func testAClipboardThatDoesNotTakeItIsReported() async throws {
        let app = try app(clipboard: Clipboard(write: { _ in false }))
        open(Self.derivation, on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all.joined(separator: " "), LaTeXCopy.notWritten.words)
        await app.shutdown()
    }
}
