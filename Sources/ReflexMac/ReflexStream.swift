import CoreMedia
import LiveWatchCore
import os
import ReflexCore
import ScreenCaptureKit
import WispHandsCore

/// Live pictures of one area of a display, 120 in a second at most, in the pixels that Claude's picture has: a change is there after some 10 ms. macOS shows its
/// sharing sign meanwhile. Wisp's own windows and those of password managers are not in them.
final class ReflexStream: NSObject, ReflexEyes, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {  // everything mutable is guarded by `condition`
    private static let picturesInASecond: Int32 = 120
    private static let patience: Duration = .seconds(3)
    private static let log = Logger(subsystem: "com.valen.wisp", category: "reflex")

    private let area: PixelRect
    private let clock = HostClock()
    private let queue = DispatchQueue(label: "wisp.reflex.eyes", qos: .userInteractive)
    private let condition = NSCondition()
    private var picture: ColorPicture?, serial = 0, isOver = false
    private var hear: (@Sendable (ColorPicture) -> Void)?
    private var stream: SCStream?

    init(area: PixelRect) { self.area = area }

    // MARK: - Beginning and end

    /// - Parameter place: The same area on the desktop.
    /// - Returns: Once there is a first picture. Throws if none comes.
    func start(_ content: SCShareableContent, at place: CGRect) async throws {
        guard let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: place.midX, y: place.midY)) }) else { throw ReflexRefusal.noPictures }
        let own = ProcessInfo.processInfo.processIdentifier
        let leftOut = content.applications.filter { $0.processID == own || LeftOutApps.contains($0.bundleIdentifier) }
        let filter = SCContentFilter(display: display, excludingApplications: leftOut, exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: Self.configuration(area, place.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)), delegate: self)
        self.stream = stream
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await ScreenCall.answer(within: Self.patience, late: { [weak self] in await self?.stop() }) { try await stream.startCapture() }
            try await firstPicture()
        } catch {
            Self.log.error("No live pictures: \((error as NSError).code)")
            // Also when it was cancelled: nobody else knows of it yet, and it would go on for good.
            await stop()
            throw ReflexRefusal.noPictures
        }
    }

    private func firstPicture() async throws {
        let limit = clock.now() + 1
        while newest == nil {
            guard clock.now() < limit else { throw ReflexRefusal.noPictures }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    static func configuration(_ area: PixelRect, _ source: CGRect) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        (configuration.width, configuration.height, configuration.sourceRect) = (area.width, area.height, source)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: picturesInASecond)
        configuration.queueDepth = 5
        return configuration
    }

    func stop() async {
        let stream = condition.withLock {
            isOver = true
            condition.broadcast()
            return self.stream
        }
        guard let stream else { return }
        // Of its own, because whoever stops it is mostly cancelled by now.
        let ending = Task { try await ScreenCall.answer(within: Self.patience) { try await stream.stopCapture() } }
        do { try await ending.value } catch {
            Self.log.info("Stopping the live pictures: \((error as NSError).code)")  // mostly because they had ended by themselves
        }
    }

    // MARK: - Pictures

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = (info[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:)), [.complete, .started].contains(status), let buffer = sample.imageBuffer else { return }
        take(buffer, shownAt: (info[.displayTime] as? NSNumber)?.uint64Value)
    }

    /// - Parameter ticks: When it was shown. A picture that is about to be shown counts from now on.
    func take(_ buffer: CVPixelBuffer, shownAt ticks: UInt64?) {
        let now = clock.now(), at = min(ticks.map(HostClock.seconds) ?? now, now)
        guard let picture = Self.copy(buffer, area, at: at, serial: condition.withLock { serial + 1 }) else { return }
        // Before anybody can see it, so that whoever looks at it knows by now what has changed in it.
        condition.withLock { hear }?(picture)
        condition.withLock {
            (self.picture, serial) = (picture, picture.serial)
            condition.broadcast()
        }
    }

    /// The stream has only a few buffers, so none is kept.
    static func copy(_ buffer: CVPixelBuffer, _ area: PixelRect, at: Double, serial: Int) -> ColorPicture? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA, CVPixelBufferGetWidth(buffer) == area.width, CVPixelBufferGetHeight(buffer) == area.height,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer), row = area.width * 4
        return ColorPicture(frame: area, at: at, serial: serial) { bytes in
            for y in 0..<area.height { memcpy(bytes + y * row, start + y * stride, row) }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Self.log.notice("The live pictures have ended: \((error as NSError).code)")
        condition.withLock {
            isOver = true
            condition.broadcast()
        }
    }

    /// Whether they have ended by themselves, as when the person ends the recording in the menu bar.
    var hasEnded: Bool { condition.withLock { isOver } }

    // MARK: - ReflexEyes

    var newest: ColorPicture? { condition.withLock { picture } }

    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) { condition.withLock { self.hear = hear } }

    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        condition.withLock {
            while self.serial <= serial, !isOver {
                let left = moment - clock.now()
                guard left > 0, condition.wait(until: Date(timeIntervalSinceNow: left)) else { break }
            }
            return self.serial > serial ? picture : nil
        }
    }
}
