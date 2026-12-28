import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Whole questions with two displays, asked while a scripted pointer moves. No window is opened.
@MainActor
class TraceTestCase: PlanTestCase {
    /// One picture or text of a request.
    enum Block: Equatable {
        case picture(Data)
        case text(String)
    }

    /// The parts of a display that were asked for, in the order they were.
    final class Requested: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [CGRect] = []
        var parts: [CGRect] { lock.withLock { all } }
        func add(_ part: CGRect) { lock.withLock { all += [part] } }
    }

    let requested = Requested()
    /// What was copied last. The user's clipboard is never touched.
    private(set) var copied: String?
    private(set) var places: [CGPoint] = []

    override func setUp() async throws {
        StubAPI.reset()
        places = []
        copied = nil
    }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    /// Both displays, with parts as sharp as the displays are: twice as many pixels as points.
    func shots() -> [Shot] {
        let requested = requested
        return TwoDisplays.shots().map { whole in
            Shot(displayFrame: whole.displayFrame, hidesWisp: true, take: whole.take, takePart: { part in
                requested.add(part)
                let size = CloseUp.frame(of: part, scale: 2).size
                return await SyntheticScreen.blank(size)
            })
        }
    }

    func app(_ pointer: ScriptedPointer, hearing script: SpokenScript = SpokenScript(), shots: (() -> [Shot])? = nil) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { [weak self] in shots?() ?? self?.shots() ?? [] }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: pointer.place
            ),
            drawings: Self.drawings(), clipboard: Clipboard(write: { [weak self] in self?.copied = $0.string(forType: .string); return true })
        ), defaults: defaults)
        app.onPoint = { [weak self] in self?.places += [$0] }
        return app
    }

    /// Holds the keys for as long as the pointer takes, and waits for the answer.
    func askAloud(_ app: AppState, _ pointer: ScriptedPointer, whileHeld check: () throws -> Void = {}) async throws {
        let before = StubAPI.questions.count
        try await sayAloud(app, pointer, whileHeld: check)
        XCTAssertGreaterThan(StubAPI.questions.count, before, "It went to Claude")
    }

    /// The same for a sentence that Wisp may answer by itself.
    func sayAloud(_ app: AppState, _ pointer: ScriptedPointer, whileHeld check: () throws -> Void = {}) async throws {
        pointer.start()
        app.beginListening()
        try await Task.sleep(for: .seconds(max(pointer.seconds, 0.45) + 0.15))
        try check()
        app.finishListening()
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    func body(_ request: URLRequest?) throws -> Data {
        let stream = try XCTUnwrap(request?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var (body, buffer) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[..<count]) }
        return body
    }

    /// The newest question as Claude gets it.
    func sent() throws -> [Block] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body(StubAPI.questions.last)) as? [String: Any])
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        return try XCTUnwrap(messages.last?["content"] as? [[String: Any]]).map { block in
            if let text = block["text"] as? String { return .text(text) }
            let source = try XCTUnwrap(block["source"] as? [String: Any])
            return .picture(try XCTUnwrap(Data(base64Encoded: source["data"] as? String ?? "")))
        }
    }

    func texts() throws -> [String] { try sent().compactMap { if case let .text(text) = $0 { text } else { nil } } }

    // MARK: Boards

    /// The pointer is out of the way, so a board is always at the same place.
    static func drawings() -> Drawings {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 100, y: 100) })
        drawings.voice = { 0 }  // boards come with it, as in the app
        return drawings
    }

    /// Puts a board on the screen, the way an answer does.
    @discardableResult
    static func draw(_ lines: String, on drawings: Drawings? = nil) throws -> OpenBoard {
        let drawings = drawings ?? Self.drawings()
        _ = drawings.begin(question: "Explain it", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: lines + "\n") + drawings.finish()
        drawings.tellTheRest()  // all of it was heard
        return try XCTUnwrap(drawings.boards.last)
    }
}

extension OpenBoard {
    /// Where a part of the board is on the desktop.
    func area(of id: String) throws -> CGRect {
        let frame = try XCTUnwrap(laidOut.parts.first { $0.id == id }).frame
        return CGRect(x: paperFrame.minX + frame.minX, y: paperFrame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The box of an oval around the sheet. From 1.42 times its size on, the oval clears the corners.
    func ring(_ times: CGFloat) -> CGRect {
        paperFrame.insetBy(dx: -paperFrame.width * (times - 1) / 2, dy: -paperFrame.height * (times - 1) / 2)
    }

    /// The box of an oval that goes around these parts and hardly farther.
    func loop(around ids: String...) throws -> CGRect {
        let box = try ids.map(area).reduce(CGRect.null) { $0.union($1) }
        return box.insetBy(dx: -box.width * 0.2, dy: -box.height * 0.2)
    }
}
