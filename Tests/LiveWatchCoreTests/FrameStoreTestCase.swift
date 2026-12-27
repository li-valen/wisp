import LiveWatchCore
import LiveWatchFakes
import XCTest

/// What the tests of `FrameStore` share: two displays, a clock and short ways to fill the store.
class FrameStoreTestCase: XCTestCase {
    let clock = VirtualClock()
    let store = FrameStore()
    let main = LiveDisplay.madeUp(id: 1)
    let side = LiveDisplay.madeUp(id: 2, x: 480)

    func at(_ milliseconds: Int) -> ContinuousClock.Instant { clock.at(.milliseconds(milliseconds)) }

    /// A plain picture on the main display, unless it says otherwise.
    func show(_ shade: UInt8, on display: LiveDisplay? = nil, at moment: Int, run: Int) {
        let display = display ?? main
        let gray = GrayImage.plain(width: display.pixelWidth, height: display.pixelHeight, shade: shade)
        store.add(MadeUpPicture(serial: Int(shade)), gray: gray, of: display, at: at(moment), run: run)
    }

    func shade(of frame: LiveFrame?) -> UInt8? { frame?.gray[0, 0] }

    /// Waits, in real time but briefly, for something another task does.
    func until(file: StaticString = #filePath, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while !isTrue() {
            guard ContinuousClock.now < giveUp else { return XCTFail("it never happened", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func assertThrows(
        _ expected: LiveFeedError, file: StaticString = #filePath, line: UInt = #line, _ work: () async throws -> Void
    ) async {
        do {
            try await work()
            XCTFail("it should have thrown \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? LiveFeedError, expected, file: file, line: line)
        }
    }
}
