import CoreGraphics
import HeadStartCore
import LiveWatchCore
import LiveWatchFakes
import WispCore
import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// Whole questions on a Mac that can be watched. The camera, the feed, the Mac and Claude are made up: nothing is captured, clicked,
/// opened or said aloud, and nobody is asked for real.
@MainActor
class WatchTestCase: PlanTestCase {
    static let display = LiveDisplay(id: 1, pixelWidth: 320, pixelHeight: 200, frame: CGRect(x: 0, y: 0, width: 480, height: 300))
    /// The same place, as AppKit counts it.
    static var frame: CGRect { QuartzSpace.flipped(display.frame, mainHeight: TaskCamera.mainHeight) }

    let feed = FakeFeed(displays: [WatchTestCase.display])
    let keyboard = FakeKeyboard()
    var ears = ScriptedEars()
    /// What the camera would see, and how often it was asked.
    private(set) var page = GrayImage.speckled()
    private(set) var picturesTaken = 0
    var saysYes = true

    override func setUp() async throws {
        StubAPI.reset()
        show(page)
    }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    /// On the screen from now on. True for the whole test.
    func show(_ gray: GrayImage) {
        page = gray
        feed.connect([Self.display])
        feed.show(gray, on: Self.display, at: .now)
        feed.stayStill(until: .now + .seconds(60))
    }

    /// What a long page shows after a scroll by so many pixels.
    func scrolled(by rows: Int) throws -> GrayImage {
        try XCTUnwrap(GrayImage.speckled(width: 320, height: 300).cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)))
    }

    // MARK: - The app

    func settings() throws -> UserDefaults { try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path)) }

    func app(
        _ hands: NotedHands, listing: (any ElementListing)? = nil, hasFeed: Bool = true, hasHeadStart: Bool = false, pages: any PageReading = NoPages()
    ) throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        connector.choose(.apiKey)
        let tools = hands.tools
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ears),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }), camera: camera(hasFeed: hasFeed),
            drawings: Drawings(displays: { [Display(frame: Self.frame, visibleFrame: Self.frame)] }, pointer: { .zero }),
            keyboard: keyboard.keyboard, early: hasHeadStart ? EarlyMac(mark: { ScreenMark(front: "1", displays: [], pointer: .zero, inputs: 0) }) : nil,
            hands: {
                HandsTools(listing: listing ?? tools.listing, hands: hands, settling: hands, watcher: tools.watcher, poster: hands)
            },
            pages: pages, confirmRisk: { [weak self] _, _ in self?.saysYes ?? false }
        ), defaults: defaults)
        app.permissions.pictureAttempted(isAllowed: true)
        app.connectShortcut()
        return app
    }

    private func camera(hasFeed: Bool) -> Camera {
        let feed = feed
        let shot = Shot(displayFrame: Self.frame, hidesWisp: true) { [weak self] in
            guard let self else { throw CancellationError() }
            return try await picture()
        }
        return Camera(find: { [shot] }, displayFrames: { [Self.frame] }, pointer: { CGPoint(x: -50, y: -50) }, feed: hasFeed ? { feed } : nil)
    }

    private func picture() throws -> CGImage {
        picturesTaken += 1
        let source = try XCTUnwrap(CGImageSourceCreateWithData(page.encoded() as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    // MARK: - Asking

    /// What Claude writes, one reply for each question. "@do" gets the ending of this launch.
    func answer(_ replies: String...) {
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    func finish(_ app: AppState) async throws {
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    /// Until the live view has its first frame, everything goes by the camera.
    func watching(_ app: AppState) async throws {
        try await eventually("the live view is on") { self.feed.holdCount == 1 }
        try await Task.sleep(for: .milliseconds(60))  // it still has to read the camera's picture
    }

    func assertOff(_ why: String, line: UInt = #line) async throws {
        let giveUp = ContinuousClock.now + .seconds(2)
        while feed.holdCount > 0, ContinuousClock.now < giveUp { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertEqual(feed.holdCount, 0, "still watched after \(why)", line: line)
    }

    /// Who took the pictures of each question that was asked: the made-up feed writes text instead of a JPEG.
    func whoTookThem() throws -> [[String]] {
        try StubAPI.questions.map { request in
            let body = try XCTUnwrap(StubAPI.body(of: request))
            return body.matches(of: #/"data":"([^"]*)"/#).compactMap { Data(base64Encoded: String($0.1)) }
                .map { String(decoding: $0.prefix(5), as: UTF8.self) == "frame" ? "live" : "camera" }
        }
    }
}

extension StubAPI {
    /// A request keeps its body in a stream once it is on its way. It can only be read once.
    static func body(of request: URLRequest) -> String? {
        guard let stream = request.httpBodyStream else { return request.httpBody.map { String(decoding: $0, as: UTF8.self) } }
        stream.open()
        defer { stream.close() }
        var (data, buffer) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Notes where the hands' own listing is told to look.
final class NotedAims: ElementListing, @unchecked Sendable {
    private let listing: any ElementListing
    private let lock = NSLock()
    private var pixels: [PicturePixel] = []

    init(_ listing: any ElementListing) { self.listing = listing }

    var clicks: [PicturePixel] { lock.withLock { pixels } }

    func begin() async { await listing.begin() }
    func read() async throws -> ElementList { try await listing.read() }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        if case let .click(.pixel(pixel), _) = command { lock.withLock { pixels.append(pixel) } }
        return try await listing.aim(command, on: screens)
    }
}
