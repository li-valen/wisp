import CoreMedia
import LiveWatchCore
import os
import ScreenCaptureKit

/// A display as ScreenCaptureKit knows it.
struct MacDisplay: DisplaySource, @unchecked Sendable {  // the filter never changes
    let display: LiveDisplay
    let hidesWisp: Bool
    let filter: SCContentFilter

    func stream(_ report: @escaping @Sendable (StreamEvent) -> Void) -> any DisplayStreaming {
        DisplayStream(self, report)
    }

    func picture() async throws -> CVPixelBuffer {
        let sample = try await SCScreenshotManager.captureSampleBuffer(
            contentFilter: filter, configuration: Self.configuration(for: display)
        )
        guard let buffer = sample.imageBuffer else { throw LiveFeedError.failed("the picture is empty") }
        return buffer
    }

    /// The same for the stream and for single pictures, so that a screen that did not change looks the same in both.
    static func configuration(for display: LiveDisplay) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = display.pixelWidth
        configuration.height = display.pixelHeight
        configuration.pixelFormat = BufferPicture.format
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        // Or every move of the mouse would be a change. `PointerArrow` draws it in.
        configuration.showsCursor = false
        configuration.minimumFrameInterval = CMTime(
            value: CMTimeValue(WatchTiming.frameInterval / .milliseconds(1)), timescale: 1000
        )
        configuration.queueDepth = 5
        return configuration
    }
}

/// A running capture of one display.
struct DisplayStream: DisplayStreaming, @unchecked Sendable {  // SCStream may be used from any thread
    private static let log = Logger(subsystem: "com.valen.wisp", category: "live screen")

    private let listener: StreamListener
    private let stream: SCStream

    init(_ source: MacDisplay, _ report: @escaping @Sendable (StreamEvent) -> Void) {
        listener = StreamListener(report)
        stream = SCStream(
            filter: source.filter, configuration: MacDisplay.configuration(for: source.display), delegate: listener
        )
    }

    func start() async throws {
        try stream.addStreamOutput(listener, type: .screen, sampleHandlerQueue: listener.queue)
        try await stream.startCapture()
    }

    func leaveOut(wispIn source: any DisplaySource) async throws {
        guard let source = source as? MacDisplay else { return }
        try await stream.updateContentFilter(source.filter)
    }

    func stop() async {
        listener.close()
        do {
            try await stream.stopCapture()
        } catch {
            // Mostly because it had stopped by itself. Whatever it was, nobody holds on to the stream after this.
            let reason = error as NSError
            Self.log.info("stopping a stream: \(reason.domain, privacy: .public) \(reason.code, privacy: .public)")
        }
    }
}

/// Hears what ScreenCaptureKit has to say about one stream.
final class StreamListener: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "wisp.live.screen", qos: .userInitiated)
    private let report: @Sendable (StreamEvent) -> Void
    private let isClosed = OSAllocatedUnfairLock(initialState: false)
    /// Only touched on `queue`.
    private var reader = SampleReader()

    init(_ report: @escaping @Sendable (StreamEvent) -> Void) {
        self.report = report
    }

    func close() { isClosed.withLock { $0 = true } }

    func hear(_ sample: CMSampleBuffer) {
        guard !isClosed.withLock({ $0 }) else { return }
        let (next, event) = reader.reading(sample)
        reader = next
        if let event { report(event) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        hear(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { ended(because: error) }

    func ended(because error: any Error) {
        guard !isClosed.withLock({ $0 }) else { return }
        report(.stopped(LiveFeedError(capturing: error)))
    }
}
