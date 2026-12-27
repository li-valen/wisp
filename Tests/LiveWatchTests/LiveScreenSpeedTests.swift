import CoreMedia
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// How much LiveScreen costs, on made-up buffers as large as the pictures of a 14-inch MacBook Pro. Only on demand, because it
/// says something about a release build alone:
///
///     LIVE_SCREEN_SPEED=1 swift test -c release -Xswiftc -enable-testing --filter LiveScreenSpeed
final class LiveScreenSpeedTests: XCTestCase {
    private let display = LiveDisplay(
        id: 1, pixelWidth: 1596, pixelHeight: 1036, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)
    )
    private let clock = SystemWatchClock()

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_SCREEN_SPEED"] == "1", "only on demand")
    }

    private func buffer(seed: Int) throws -> CVPixelBuffer {
        try MadeUpBuffer.planes(width: 1596, height: 1036) { x, y in
            let shade = Double(64 + (x / 5 &* 31 ^ y / 9 &* 17 ^ seed) & 0x7F)
            return MadeUpColor(red: shade, green: shade, blue: 255 - shade)
        }
    }

    private func measure(_ name: String, times: Int = 300, _ work: (Int) throws -> Void) rethrows {
        let took = try (0..<times).map { round in
            let start = ContinuousClock.now
            try work(round)
            return start.duration(to: .now) / .milliseconds(1)
        }.sorted()
        let figures = [took[times / 2], took[times * 95 / 100]].map { String(format: "%.4f", $0) }
        print("SPEED \(name): median \(figures[0]) ms, 95% \(figures[1]) ms")
    }

    func testWhatEachKindOfFrameCosts() throws {
        let store = FrameStore()
        let run = store.take(at: clock.now).run
        store.watch([display], run: run)
        let intake = FrameIntake(store: store, display: display, run: run, clock: clock)
        let (one, two) = (try buffer(seed: 1), try buffer(seed: 2))
        let low = try buffer(seed: 1)
        MadeUpBuffer.poke(low, plane: 0, x: 1_500, y: 1_000)

        let listener = StreamListener { event in
            do { try intake.take(event) } catch { XCTFail("\(error)") }
        }
        listener.hear(try MadeUpBuffer.sample(.complete, shown: mach_absolute_time(), of: one))
        let idle = try MadeUpBuffer.sample(.idle, shown: mach_absolute_time(), of: one)
        measure("nothing new (idle), from the sample on") { _ in listener.hear(idle) }
        try measure("drawn again, same pixels") { _ in try intake.take(.picture(one, at: nil, row: 0)) }
        try measure("new picture") { round in try intake.take(.picture(round.isMultiple(of: 2) ? two : one, at: nil, row: 0)) }
        for row in [0, 1_000] {
            try measure("one letter far down, looking first at row \(row)") { round in
                try intake.take(.picture(round.isMultiple(of: 2) ? low : one, at: nil, row: row))
            }
        }
        measure("the newest frame") { _ in XCTAssertNotNil(store.newest(of: 1)) }
    }

    func testWhatAPictureForClaudeCosts() throws {
        let picture = try XCTUnwrap(BufferPicture(buffer(seed: 1)))
        let part = PixelRect(x: 300, y: 300, width: 400, height: 280)
        let pointer = CGPoint(x: 700, y: 500)
        try measure("JPEG of all", times: 40) { _ in _ = try picture.jpeg(of: display.bounds, pointer: pointer) }
        try measure("JPEG of a part", times: 40) { _ in _ = try picture.jpeg(of: part, pointer: nil) }
    }
}
