import CoreGraphics
import CoreVideo
import Foundation
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Something a test holds up and then lets go on.
actor Gate {
    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(isOpen: Bool = true) {
        self.isOpen = isOpen
    }

    func pass() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func close() { isOpen = false }
}

/// ScreenCaptureKit without a screen: the displays, streams and pictures that the test makes up. Everything it is asked to do
/// is in `log`, with the milliseconds on the test's clock.
final class FakeScreens: ScreenFinding, @unchecked Sendable {
    let log = CallLog()
    let clock: VirtualClock
    /// Close them to see what happens while macOS takes its time.
    let findGate = Gate()
    let startGate = Gate()
    let pictureGate = Gate()

    /// Guards everything below.
    private let lock = NSLock()
    private var displays: [LiveDisplay]
    private var hidesWisp = true
    private var allowed = true
    private var firstBuffer: CVPixelBuffer?
    private var findError: LiveFeedError?
    private var startErrors: [CGDirectDisplayID: LiveFeedError] = [:]
    private var pictureResult: Result<CVPixelBuffer, LiveFeedError> = .failure(.failed("the test has no picture"))
    private var made: [FakeStream] = []
    private var listeners: [AsyncStream<ScreensChange>.Continuation] = []

    init(displays: [LiveDisplay], clock: VirtualClock) {
        self.displays = displays
        self.clock = clock
    }

    func note(_ entry: String) {
        log.add("\(entry) at \(Int(clock.start.duration(to: clock.now) / .milliseconds(1)))")
    }

    // MARK: - For the test

    func connect(_ displays: [LiveDisplay]) { lock.withLock { self.displays = displays } }
    func allow(_ isAllowed: Bool) { lock.withLock { allowed = isAllowed } }
    func showWisp(isHidden: Bool) { lock.withLock { hidesWisp = isHidden } }
    func failToFind(_ error: LiveFeedError?) { lock.withLock { findError = error } }
    func failToStart(_ display: LiveDisplay, _ error: LiveFeedError?) { lock.withLock { startErrors[display.id] = error } }
    func answerPictures(with result: Result<CVPixelBuffer, LiveFeedError>) { lock.withLock { pictureResult = result } }
    /// From now on every stream begins with this picture, as real ones do.
    func beginStreams(with buffer: CVPixelBuffer) { lock.withLock { firstBuffer = buffer } }
    func tell(_ change: ScreensChange) { lock.withLock { listeners }.forEach { $0.yield(change) } }

    /// Every stream so far, also those that have stopped.
    var streams: [FakeStream] { lock.withLock { made } }
    var capturing: [FakeStream] { streams.filter(\.isCapturing) }
    var listenerCount: Int { lock.withLock { listeners.count } }

    /// The newest stream of that display.
    func stream(of display: LiveDisplay) throws -> FakeStream {
        try XCTUnwrap(streams.last { $0.display.id == display.id }, "no stream for display \(display.id)")
    }

    // MARK: - ScreenFinding

    var isAllowed: Bool { lock.withLock { allowed } }

    func find() async throws -> [any DisplaySource] {
        note("find")
        await findGate.pass()
        return try lock.withLock {
            if let findError { throw findError }
            return displays.map { FakeSource(display: $0, hidesWisp: hidesWisp, screens: self) }
        }
    }

    func changes() -> AsyncStream<ScreensChange> {
        let (stream, continuation) = AsyncStream.makeStream(of: ScreensChange.self)
        lock.withLock { listeners.append(continuation) }
        return stream
    }

    // MARK: - For the sources and streams

    fileprivate func add(_ stream: FakeStream) { lock.withLock { made.append(stream) } }
    fileprivate var firstPicture: CVPixelBuffer? { lock.withLock { firstBuffer } }
    fileprivate func startError(of display: CGDirectDisplayID) -> LiveFeedError? { lock.withLock { startErrors[display] } }

    fileprivate func picture(of display: LiveDisplay) async throws -> CVPixelBuffer {
        note("picture \(display.id)")
        await pictureGate.pass()
        return try lock.withLock { pictureResult }.get()
    }
}

struct FakeSource: DisplaySource {
    let display: LiveDisplay
    let hidesWisp: Bool
    let screens: FakeScreens

    func stream(_ report: @escaping @Sendable (StreamEvent) -> Void) -> any DisplayStreaming {
        let stream = FakeStream(display: display, screens: screens, report: report)
        screens.add(stream)
        return stream
    }

    func picture() async throws -> CVPixelBuffer { try await screens.picture(of: display) }
}

final class FakeStream: DisplayStreaming, @unchecked Sendable {
    let display: LiveDisplay
    private let screens: FakeScreens
    private let report: @Sendable (StreamEvent) -> Void
    private let lock = NSLock()
    private var capturing = false

    init(display: LiveDisplay, screens: FakeScreens, report: @escaping @Sendable (StreamEvent) -> Void) {
        self.display = display
        self.screens = screens
        self.report = report
    }

    var isCapturing: Bool { lock.withLock { capturing } }

    func start() async throws {
        screens.note("start \(display.id)")
        await screens.startGate.pass()
        if let error = screens.startError(of: display.id) { throw error }
        lock.withLock { capturing = true }
        if let buffer = screens.firstPicture { send(.picture(buffer, at: nil, row: 0)) }
    }

    func leaveOut(wispIn source: any DisplaySource) async throws { screens.note("filter \(display.id)") }

    func stop() async {
        screens.note("stop \(display.id)")
        lock.withLock { capturing = false }
    }

    /// What macOS would send.
    func send(_ event: StreamEvent) { report(event) }

    func show(_ color: MadeUpColor, at moment: ContinuousClock.Instant) throws {
        let (width, height) = (display.pixelWidth, display.pixelHeight)
        send(.picture(try MadeUpBuffer.planes(width: width, height: height) { _, _ in color }, at: moment, row: 0))
    }

    /// macOS ends it.
    func fail(_ error: LiveFeedError) {
        lock.withLock { capturing = false }
        send(.stopped(error))
    }
}
