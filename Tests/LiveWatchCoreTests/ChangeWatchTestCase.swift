import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// A page on one display, for the tests of `ChangeWatch`.
class ChangeWatchTestCase: XCTestCase {
    let clock = VirtualClock()
    let feed = FakeFeed()
    let page = GrayImage.speckled()
    let button = PixelRect(x: 40, y: 40, width: 32, height: 16)
    lazy var watch = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)

    /// Shows a picture at this moment.
    @discardableResult
    func show(_ picture: GrayImage, on display: LiveDisplay = .madeUp()) -> LiveFrame {
        feed.show(picture, on: display, at: clock.now)
    }

    /// Has been watching a page that stands still for five seconds. The step begins now.
    func beginWatching() async -> ContinuousClock.Instant {
        show(page)
        await watch.begin()
        await clock.advance(by: .seconds(5))
        return clock.now
    }

    /// The answer to a question that should not have to wait. Fails if it does, because nobody moves the clock meanwhile.
    func atOnce<Value: Sendable>(_ question: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await ChangeAnswer(clock, question).value()
    }

    func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> PixelRect {
        PixelRect(x: x, y: y, width: width, height: height)
    }
}
