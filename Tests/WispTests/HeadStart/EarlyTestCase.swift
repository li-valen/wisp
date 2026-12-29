import CoreGraphics
import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole spoken questions with a head start, on a Mac that is made up: nothing is captured, clicked, opened or said aloud, nobody is asked
/// for real, and Claude is `StubAPI` or `fake-claude`.
@MainActor
class EarlyTestCase: PlanTestCase {
    /// What is in front, where the pointer is and what is on the screens. A test changes it while the keys are down.
    final class MadeUpMac: @unchecked Sendable {
        private let lock = NSLock()
        private var pictures = 0, sharpPictures = 0
        var picturesTaken: Int { lock.withLock { pictures } }
        var sharpPicturesTaken: Int { lock.withLock { sharpPictures } }
        private var windows: [DeskWindow]?
        /// Where the windows are, the frontmost first. Read together with the pictures.
        var desk: [DeskWindow]? {
            get { lock.withLock { windows } }
            set { lock.withLock { windows = newValue } }
        }
        func tookPicture() { lock.withLock { pictures += 1 } }
        func tookSharpPicture() { lock.withLock { sharpPictures += 1 } }

        @MainActor var front = "1/1"
        @MainActor var pointer = CGPoint(x: 700, y: 500)
        @MainActor var inputs: UInt32 = 0
        @MainActor var keyPresses: UInt32 = 0
        /// How much of the page is there. Changes the pictures and nothing else.
        @MainActor var page = 0.0
        @MainActor var selection = "Let v be in the kernel."
        @MainActor var apps: [AppName] = []
        @MainActor var folders: [OpenNames.Folder] = []
        @MainActor var opened: [String] = []
        @MainActor var opensAt: ((String) -> Void)?
    }

    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    static let size = PixelSize(width: 1600, height: 1039)
    let mac = MadeUpMac()
    let heard = Heard()
    var hands = NotedHands()
    var pages: any PageReading = NoPages()
    var memory = Memory()
    var ears = ScriptedEars()
    var riskQuestions = 0
    var isAccessibilityAllowed = true
    var hasTakenPictures = true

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

    // MARK: - The app

    func app(_ words: String = "where do I find the chart button", via kind: ConnectionKind = .apiKey, isOn: Bool = true, session: URLSession? = nil, others: OtherDesk? = nil) throws -> AppState {
        ears = ScriptedEars(Self.script(words))
        let defaults = try settings()
        defaults.set(isOn, forKey: Switch.headStart.rawValue)
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: session ?? StubAPI.session()), defaults: defaults, others: others
        )
        try connector.loadKey()
        connector.choose(kind)
        let mac = mac
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { mac.pointer })
        drawings.frontApp = { 100 }
        let isAllowed = isAccessibilityAllowed
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(
                defaults: defaults, reader: PermissionReader(screen: { true }, microphone: { true }, speech: { true }, accessibility: { isAllowed })
            ),
            dictation: Dictation(ears: ears), speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }), camera: camera(), drawings: drawings,
            proofs: ProofDesk(readSelection: { SelectedText(mac.selection) }, frontApp: { 100 }), tutor: Tutor(window: { 7 }), memory: memory,
            clipboard: Clipboard(write: { _ in true }), early: earlyMac(), hands: { [hands] in hands.tools }, pages: pages,
            confirmRisk: { [weak self] _, _ in
                self?.riskQuestions += 1
                return false
            }
        ), defaults: defaults)
        // What macOS asks before the first picture was answered long ago.
        if hasTakenPictures { app.permissions.pictureAttempted(isAllowed: true) }
        return app
    }

    private func earlyMac() -> EarlyMac {
        let mac = mac
        return EarlyMac(
            mark: { ScreenMark(front: mac.front, displays: [TwoDisplays.laptop.frame], pointer: mac.pointer, inputs: mac.inputs) },
            keyPresses: { _ in mac.keyPresses }, apps: { mac.apps }, folders: { mac.folders },
            bringForward: { app in
                mac.opened += [app.name]
                mac.front = app.name
                mac.opensAt?(app.name)
            }
        )
    }

    private func camera() -> Camera {
        let mac = mac
        let shot = Shot(displayFrame: TwoDisplays.laptop.frame, hidesWisp: true, take: {
            mac.tookPicture()
            return await Self.picture(of: mac.page)
        }, takeSharp: { edge in
            mac.tookSharpPicture()
            return await SyntheticScreen.blank(PixelSize(width: edge, height: edge / 2))
        }, takePart: { _ in await SyntheticScreen.blank(PixelSize(width: 40, height: 40)) })
        return Camera(find: { [shot] }, displayFrames: { [TwoDisplays.laptop.frame] }, pointer: { mac.pointer }, windows: { mac.desk })
    }

    /// A white page that has loaded so far.
    private static func picture(of page: Double) -> CGImage {
        let context = CGContext(
            data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        )!
        context.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: Double(size.width), height: Double(size.height) * page))
        return context.makeImage()!
    }

    // MARK: - Talking

    /// Says the words in 400 ms, whatever they are. Their text is there 280 ms later, so a question goes out about 930 ms after the press.
    static func script(_ words: String) -> SpokenScript {
        let all = words.split(separator: " ").map(String.init)
        var script = SpokenScript()
        script.timedWords = all.enumerated().map { .init($0.element, 400 * $0.offset / all.count ... 400 * ($0.offset + 1) / all.count) }
        return script
    }

    /// Long enough for a question to go out early and for its answer to be here.
    nonisolated static let longHold = 1500

    func pass(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    /// Holds the keys, lets a test look at the state right before the release, and waits for the end of the answer.
    func hold(_ app: AppState, for milliseconds: Int = longHold, _ words: String? = nil, beforeRelease check: () async throws -> Void = {}) async throws {
        if let words { ears.script = Self.script(words) }
        app.beginListening()
        try await pass(milliseconds)
        try await check()
        app.finishListening()
        try await finish(app)
    }

    func finish(_ app: AppState) async throws {
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    /// What Claude writes, one reply for each question. "@do" gets the ending of this launch.
    func answer(_ replies: String...) {
        StubAPI.script(replies.map { reply in
            let text = Array(reply.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " "))
            return stride(from: 0, to: text.count, by: 7).map { String(text[$0 ..< min($0 + 7, text.count)]) }
        })
    }

    // MARK: - What Claude got

    /// Everything of one request but the pictures themselves.
    struct Sent: Equatable {
        let system: String
        let model: String
        let texts: [String]
        let earlier: [String]
        let pictures: [Int]
        var prompt: String { texts.last ?? "" }
    }

    private var read: [Int: Sent] = [:]

    /// The body of a request can only be read once.
    func sent(_ index: Int) throws -> Sent {
        if let known = read[index] { return known }
        let request = try XCTUnwrap(StubAPI.questions.indices.contains(index) ? StubAPI.questions[index] : nil, "question \(index)")
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let content = messages.last?["content"] as? [[String: Any]] ?? []
        let sent = Sent(
            system: (body["system"] as? [[String: Any]])?.first?["text"] as? String ?? "", model: body["model"] as? String ?? "", texts: content.compactMap { $0["text"] as? String },
            earlier: messages.dropLast().map { "\($0["role"] ?? ""): \($0["content"] ?? "")" },
            pictures: content.compactMap { (($0["source"] as? [String: Any])?["data"] as? String)?.count }
        )
        read[index] = sent
        return sent
    }

    func forgetQuestions() {
        StubAPI.reset()
        read = [:]
    }
}
