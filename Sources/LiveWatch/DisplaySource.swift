import CoreVideo
import LiveWatchCore

// What LiveScreen needs of macOS. `MacScreens` is the real thing; the tests put a stand-in here.

/// Finds the displays. Everything that can fail here throws `LiveFeedError`.
protocol ScreenFinding: Sendable {
    /// Whether Wisp may capture the screen. Never asks the user. While it is false nothing else here may be used, because that
    /// would.
    var isAllowed: Bool { get }
    /// The displays there are now, the main one first.
    func find() async throws -> [any DisplaySource]
    /// What happens to the displays from now on. Listens until its reader is gone.
    func changes() -> AsyncStream<ScreensChange>
}

enum ScreensChange: Sendable {
    /// One came, went, moved or has another size, or perhaps nothing changed.
    case displays
    /// The displays were asleep.
    case woke
}

/// One display that can be captured. Has the size its pictures get, and leaves out Wisp's windows.
protocol DisplaySource: Sendable {
    var display: LiveDisplay { get }
    /// False if Wisp had no window yet, so that there was nothing to leave out.
    var hidesWisp: Bool { get }
    /// Captures nothing before its `start`. The events come one after the other.
    func stream(_ report: @escaping @Sendable (StreamEvent) -> Void) -> any DisplayStreaming
    /// A single picture, taken now.
    func picture() async throws -> CVPixelBuffer
}

protocol DisplayStreaming: Sendable {
    func start() async throws
    /// Goes on with the source's idea of what to leave out.
    func leaveOut(wispIn source: any DisplaySource) async throws
    /// Nothing is reported any more from the moment this is called.
    func stop() async
}

enum StreamEvent {
    /// The display was drawn. `at` is when it was shown, if that is known, and `row` is the first one macOS drew: only a hint
    /// where to look, because drawing is not the same as changing.
    case picture(CVPixelBuffer, at: ContinuousClock.Instant?, row: Int)
    /// Nothing has changed until then, or until now.
    case still(at: ContinuousClock.Instant?)
    /// It ended, and not because of `stop`.
    case stopped(LiveFeedError)
}
