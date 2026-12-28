import WispCanvas
import WispCore
import WispVisuals
import XCTest
@testable import Wisp

/// Boards as Claude draws them, one of every sort that has a layout of its own.
enum ShelfFixture {
    static let flow = """
    @board flow "From click to page"
    @node a "You type an address" start
    @node b "Name \\"lookup\\"" step
    @edge a b
    @node c "Cached?" decision
    @edge b c "asks"
    @node d "Ask the server" data
    @edge c d "no"
    @group g "Over the wire" c d
    @node e "Page appears" result
    @edge d e
    @edge c e "yes"
    @focus e

    """
    static let chart = """
    @board chart "Coffee, cups a day"
    @bar "Monday" 2
    @bar "Exam week" 7.5
    @bar "Sunday" 1
    @focus "Exam week"

    """
    static let math = #"""
    @board math "Rank and nullity"
    @math "\ker T = \operatorname{span}(u_1, \dots, u_k)" "a basis of the kernel"
    @math "V = \operatorname{span}(u_1, \dots, u_k, w_1, \dots, w_r)" "extend it to all of $V$"
    @math "\im T = \operatorname{span}(T w_1, \dots, T w_r)" "since each $T u_i = 0$"
    @math "\dim V = k + r" "count the basis of $V$"
    @math "= \dim \ker T + \dim \im T" "the $T w_j$ are independent"
    @focus 5

    """#
    /// The maps arrive between the objects, which decides on what side their labels are.
    static let diagram = #"""
    @board diagram "Kill the kernel $K$ first"
    @obj g 0 0 "G"
    @obj h 0 1 "H"
    @map g h "\varphi"
    @map i h "\iota" mono
    @obj q 1 0 "G/K"
    @map g q "\pi" epi
    @map q i "\bar\varphi" dashed
    @obj i 1 1 "\im \varphi"
    @commute g h i q

    """#
    static let tree = """
    @board tree "Subspaces"
    @node v "$V$" start
    @node u "$U$"
    @edge v u

    """
    static let plane = """
    @board plane "A shear"
    @vector 1/2 1.5 "v"
    @vector -1 1
    @matrix 1 1 0 1
    @focus eigen

    """
    static let text = #"""
    @board text "Reply to Anna"
    @text "Hi Anna,"
    @text "**Friday** at ten works for me. I will bring:"
    @text "- the \"old\" drafts"
    @text "- $5 for coffee"
    @text "## Before that"
    @text "1. Pull the branch"
    @text "2. Run this, so that $T$ is up to date:"
    @code "cd ~/work && \"
    @code "  swift test --filter \"Anna\"  # costs $0"
    @text "Best,\nRobin"

    """#
    static let all = [("flow", flow), ("chart", chart), ("math", math), ("diagram", diagram), ("plane", plane), ("text", text), ("plot", plot), ("grid", grid)]
    static let plot = "@board plot \"Closing in\" -1..3 -1..7 play\n@axis \"time\" \"height\"\n@put f x^2 \"$x^2$\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1) sage\n@move run h 1.5 \"It slides in\" slow\n"
    static let grid = "@board grid \"A shear\" -2..5 -1..3 play\n@put s polygon 0,0 1,0 1,1 0,1 \"area 1\"\n@put T matrix 1,1 0,1\n@move apply T\n"

    static func board(_ text: String) -> LiveVisual {
        var splitter = AnswerSplitter()
        return (splitter.feed(text) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
    }

    static func entry(_ text: String, age: TimeInterval = 0, isPinned: Bool = false) -> ShelfEntry {
        let (laidOut, paper) = BoardSizing.sheet(of: board(text), in: BoardRoom(on: BoardSizing.laptop))
        let open = OpenBoard(id: UUID(), board: board(text), laidOut: laidOut, paper: paper, room: BoardRoom(on: BoardSizing.laptop), frame: .zero, isPinned: isPinned)
        return ShelfEntry(open, date: .now.addingTimeInterval(-age))
    }

    static func sheet(_ text: String) -> BoardSheet {
        let (laidOut, paper) = BoardSizing.sheet(of: board(text), in: BoardRoom(on: BoardSizing.laptop))
        return BoardSheet(title: entry(text).title, date: .now, laidOut: laidOut, paper: paper)
    }
}

/// Whole questions with a shelf in the folder of the test. No window is opened, and the clipboard is one of its own.
@MainActor
class ShelfTestCase: PlanTestCase {
    var boardsFolder: URL { folder.appending(path: "boards", directoryHint: .isDirectory) }
    var picturesFolder: URL { folder.appending(path: "pictures", directoryHint: .isDirectory) }
    /// Made when it is needed: there is an instance for every test in every process, and macOS drops pasteboards when there are too many.
    private(set) lazy var clipboard = NSPasteboard.withUniqueName()

    override func setUp() async throws { StubAPI.reset() }

    override func tearDown() async throws {
        StubAPI.reset()
        clipboard.releaseGlobally()
        try await super.tearDown()
    }

    func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    func app(_ script: SpokenScript = SpokenScript(), permissions: PermissionReader = .allGranted) async throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let shelf = BoardShelf(folder: boardsFolder)
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: permissions), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }
            ),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), shelf: shelf,
            clipboard: Clipboard(clipboard)
        ), defaults: defaults)
        app.boardFolder = picturesFolder
        try await eventually("the shelf was read") { shelf.isLoaded }
        return app
    }

    /// Boards from earlier days, the newest first, in a Wisp that was started just now.
    func appWithBoards(_ texts: [String], permissions: PermissionReader = .allGranted) async throws -> AppState {
        let earlier = BoardShelf(folder: boardsFolder)
        texts.enumerated().forEach { earlier.keep(ShelfFixture.entry($1, age: 90_000 * Double($0 + 1))) }
        await earlier.settle()
        return try await app(permissions: permissions)
    }

    func ask(_ app: AppState, _ question: String, answer: String) async throws {
        StubAPI.answer = [answer]
        let before = StubAPI.questions.count
        app.ask(question)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && StubAPI.questions.count > before
        }
        await app.shelf.settle()
    }

    /// The text of every file on the shelf.
    func files() throws -> [String] {
        guard FileManager.default.fileExists(atPath: boardsFolder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: boardsFolder, includingPropertiesForKeys: nil)
            .map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }
    }
}
