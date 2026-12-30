import CoreGraphics
import CoreMedia
import LiveWatchCore
import os
import ScreenCaptureKit
import WispHandsCore

/// Keeps the window that a task works in awake while others cover it.
///
/// macOS lets an app sleep one second after its window is covered. A browser then neither paints nor scrolls, and what it says about its page
/// stays as it was, so the list and every picture would show the past. A stream of the display with nothing but this window in it wakes it, however
/// small: it is four by four pixels, once a second, and nobody looks at them. A stream of the window alone, single pictures and the stream of the
/// whole display do not wake it. All of that was tried with Chrome on macOS 26.6.
///
/// macOS puts its sharing sign on the window meanwhile. So this runs only while the window of a task is not in front, and not with the switch
/// "Watch the screen during tasks" off.
public actor WindowStream: WindowWaking {
    /// How long after the start a page that slept is awake, its list right, and a picture of it new. It was 117 ms at most.
    static let waking: Duration = .milliseconds(150)
    /// How long anybody waits for macOS to begin or end it. A capture that begins later is ended as soon as it has.
    static let patience: Duration = .seconds(3)
    private static let log = Logger(subsystem: "com.valen.wisp", category: "live screen")

    /// Starts to capture the window with that number, and calls the other when it ends by itself.
    typealias Start = @Sendable (Int, @escaping @Sendable () -> Void) async throws -> any WindowCapture

    private struct Run {
        let window: Int
        /// Nil if macOS refused.
        let opening: Task<(any WindowCapture)?, Never>
    }

    private let isWanted: @Sendable () -> Bool
    private let start: Start
    private let sleep: @Sendable (Duration) async -> Void
    private var run: Run?

    /// `isWanted`: whether the person allows Wisp to watch during tasks. Asked each time, so the switch counts at once.
    public init(isWanted: @escaping @Sendable () -> Bool) {
        self.init(isWanted: isWanted, start: { try await SmallCapture(of: $0, onEnd: $1) }, sleep: { time in
            // Whoever is cancelled looks no more, so it does not matter that this ends early.
            do { try await Task.sleep(for: time) } catch { return }
        })
    }

    init(isWanted: @escaping @Sendable () -> Bool, start: @escaping Start, sleep: @escaping @Sendable (Duration) async -> Void) {
        (self.isWanted, self.start, self.sleep) = (isWanted, start, sleep)
    }

    /// Refused once, it is not tried again until the window was in front or the task is over.
    public func wake(_ window: Int) async -> Bool {
        guard isWanted() else {
            await rest()
            return false
        }
        if let run, run.window == window { return await isAwake(run) }
        let old = run
        let onEnd: @Sendable () -> Void = { [weak self] in Task { await self?.ended(window) } }
        let new = Run(window: window, opening: Task { [start, sleep] in
            do {
                let capture = try await start(window, onEnd)
                await sleep(Self.waking)
                return capture
            } catch {
                // About the capture, never about what is in the window.
                Self.log.notice("A window that is covered cannot be kept awake: \(String(describing: LiveFeedError(capturing: error)), privacy: .public)")
                return nil
            }
        })
        run = new
        await stop(old)
        return await isAwake(new)
    }

    /// Whoever was cancelled looks no more, so it does not matter what they are told.
    private func isAwake(_ run: Run) async -> Bool {
        do { return try await ScreenCall.answer(within: Self.patience) { await run.opening.value != nil } } catch { return false }
    }

    public func rest() async {
        let old = run
        run = nil
        await stop(old)
    }

    /// By itself, or because the person has ended it in the menu bar. Then it stays off.
    private func ended(_ window: Int) {
        guard run?.window == window else { return }
        run = Run(window: window, opening: Task { nil })
    }

    private func stop(_ run: Run?) async {
        guard let run else { return }
        let ending = Task { if let capture = await run.opening.value { await capture.stop() } }
        do { try await ScreenCall.answer(within: Self.patience) { await ending.value } } catch { return }  // it goes on by itself
    }
}

protocol WindowCapture: Sendable {
    func stop() async
}

/// Four by four pixels at the corner of one window.
private final class SmallCapture: NSObject, WindowCapture, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {  // SCStream may be used from any thread
    private static let size = 4
    private let queue = DispatchQueue(label: "wisp.live.awake", qos: .utility)
    private let onEnd: @Sendable () -> Void
    private var stream: SCStream?

    init(of number: Int, onEnd: @escaping @Sendable () -> Void) async throws {
        self.onEnd = onEnd
        super.init()
        // Without the permission macOS would put up a question.
        guard CGPreflightScreenCaptureAccess() else { throw LiveFeedError.notAllowed }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let window = content.windows.first(where: { Int($0.windowID) == number }),
              let display = content.displays.max(by: { $0.shows(window) < $1.shows(window) }) else { throw LiveFeedError.noSuchDisplay }
        let stream = SCStream(
            filter: SCContentFilter(display: display, including: [window]), configuration: Self.configuration(for: window, on: display),
            delegate: self
        )
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    private static func configuration(for window: SCWindow, on display: SCDisplay) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        (configuration.width, configuration.height) = (size, size)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.showsCursor = false
        // With a sheet up, a window on another desktop cannot be captured together with it.
        configuration.includeChildWindows = false
        let part = window.frame.intersection(display.frame)
        if !part.isEmpty {
            let corner = CGPoint(x: part.minX - display.frame.minX, y: part.minY - display.frame.minY)
            configuration.sourceRect = CGRect(origin: corner, size: CGSize(width: size, height: size))
        }
        return configuration
    }

    func stop() async {
        do { try await stream?.stopCapture() } catch {
            // It had stopped by itself, and nobody holds on to it after this.
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Nobody looks at it.
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { onEnd() }
}

private extension SCDisplay {
    /// How much of the window lies on it.
    func shows(_ window: SCWindow) -> Double {
        let part = frame.intersection(window.frame)
        return part.isNull ? 0 : part.width * part.height
    }
}
