import ImageIO
import WispCore
import XCTest
@testable import Wisp

/// A whole app with two Retina displays, a selection and a clock that the test sets. Claude is `StubAPI`.
@MainActor
class ProofTestCase: PlanTestCase {
    /// What the stand-ins were asked for.
    final class Notes: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var sharpPictures: Int { lock.withLock { count } }
        func tookSharpPicture() { lock.withLock { count += 1 } }
    }

    /// The size of the sharp picture of a display with this many pixels.
    static func sharp(_ native: PixelSize, via connection: ConnectionKind = .apiKey) -> PixelSize {
        ScreenCapture.pictureSize(for: native, maxEdge: ScreenCapture.sharpEdge(via: connection))
    }

    struct Sent {
        let system: String
        /// The text of the last message: one label for each picture, then what was asked.
        let labels: [String]
        let prompt: String
        let pictures: [Data]
    }

    static let laptop = PixelSize(width: 3024, height: 1964), monitor = PixelSize(width: 5120, height: 2880)

    let notes = Notes()
    var pointer = CGPoint(x: 700, y: 500)
    var selection: @MainActor () async -> SelectedText? = { nil }
    var selectionReads = 0
    /// The process of the app in front.
    var frontApp: pid_t? = 100
    var isSharpBroken = false
    var elapsed = Duration.zero
    var places: [CGPoint] = []
    private let start = ContinuousClock.now

    override func setUp() async throws {
        StubAPI.reset()
        StubAPI.answer = ["You want to show that T is onto.\n@underline 100 100 200 \"gap\"\nZero is left out."]
    }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    func settings() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
    }

    /// The displays as `ScreenCapture` finds them: each can be taken at the usual size and at the sharp one.
    func shots() -> [Shot] {
        [(TwoDisplays.laptop, Self.laptop), (TwoDisplays.monitor, Self.monitor)].map { display, native in
            let usual = SyntheticScreen.blank(ScreenCapture.pictureSize(for: native))
            let (notes, isBroken) = (notes, isSharpBroken)
            return Shot(displayFrame: display.frame, hidesWisp: true, take: { usual }, takeSharp: { edge in
                notes.tookSharpPicture()
                if isBroken { throw ScreenCaptureError.captureFailed("x") }
                return await SyntheticScreen.blank(ScreenCapture.pictureSize(for: native, maxEdge: edge))
            })
        }
    }

    func app(via kind: ConnectionKind = .apiKey, _ script: SpokenScript = SpokenScript()) throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(kind)
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { [unowned self] in pointer })
        drawings.frontApp = { [unowned self] in frontApp }
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { [unowned self] in shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { [unowned self] in pointer }
            ),
            drawings: drawings,
            proofs: ProofDesk(
                readSelection: { [unowned self] in selectionReads += 1; return await selection() },
                frontApp: { [unowned self] in frontApp },
                now: { [unowned self] in start + elapsed }
            )
        ), defaults: defaults)
        app.onPoint = { [weak self] in self?.places += [$0] }
        return app
    }

    /// Asks and waits for the end of the answer.
    func ask(_ app: AppState, _ question: String) async throws {
        let before = StubAPI.questions.count
        app.ask(question)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && StubAPI.questions.count > before
        }
    }

    /// Asks and only waits until the question is on its way, which is all that most tests need.
    func send(_ app: AppState, _ question: String) async throws -> Data {
        let before = StubAPI.questions.count
        app.ask(question)
        try await eventually("it was sent", within: 15) { StubAPI.questions.count > before }
        return try body()
    }

    private func body() throws -> Data {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var (data, buffer) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return data
    }

    func sent() throws -> Sent {
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try body()) as? [String: Any])
        let last = try XCTUnwrap((body["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]])
        let texts = last.compactMap { $0["text"] as? String }
        let pictures = last.compactMap { ($0["source"] as? [String: Any])?["data"] as? String }.compactMap { Data(base64Encoded: $0) }
        return Sent(system: (body["system"] as? [[String: Any]])?.first?["text"] as? String ?? "", labels: texts.dropLast(), prompt: try XCTUnwrap(texts.last), pictures: pictures)
    }

    static func size(of jpeg: Data) throws -> PixelSize {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return PixelSize(width: image.width, height: image.height)
    }
}
