import CoreGraphics
@testable import LiveWatch
@testable import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// What the parts add to one step of a task, at the size Claude gets. The JPEGs are real ones. Run it with `scripts/watch-bench.sh`.
///
/// Simulated like `WatchBench`. Finding an element through accessibility is not in it: that is the hands'.
final class StepBench: XCTestCase {
    private static let count = 60
    private let size = BenchSize.planned
    private lazy var feed = BenchFeed(size: size)
    private lazy var screens = feed.displays.map { $0.numbered(1) }

    override func setUpWithError() throws { try BenchMeter.skipUnlessAsked() }

    private func gate(_ memory: PictureMemory) -> SendGate {
        SendGate(frames: feed, comparing: PictureDiff(), memory: memory, oldest: .seconds(600)) { .zero }
    }

    /// In the middle of a task: before that, the listing underneath does all of it alone.
    private func openGate(_ memory: PictureMemory) async throws -> SendGate {
        let gate = gate(memory)
        try await gate.open(on: feed.displays.map(\.id))
        return gate
    }

    private func show(scrolledBy offset: Int, letter: Int? = nil) throws {
        var page = BenchPictures.page(width: size.width, height: size.height, scrolledBy: offset)
        if let letter { page = page.painting(PixelRect(x: 400 + letter * 11, y: 500, width: 9, height: 12), shade: 0) }
        let picture = try BufferPicture.converting(try BenchPictures.buffer(page))
        feed.show(picture.gray, at: .now, picture: picture)
    }

    private func measure(_ what: String, prepare: (Int) throws -> Void = { _ in }, _ work: () async throws -> Void) async throws {
        var times: [Double] = []
        for number in 0...Self.count {
            try prepare(number)
            let start = ContinuousClock.now
            try await work()
            // The first one gets Core Image going.
            if number > 0 { times.append(start.duration(to: .now).milliseconds) }
        }
        BenchMeter.report(what, BenchNumbers(times).text("ms"))
    }

    func testThePictureForTheNextTurn() async throws {
        try show(scrolledBy: 0)
        for (memory, what) in [(PictureMemory.forgotten, "a whole picture"), (.kept, "nothing new")] {
            let gate = gate(memory)
            _ = await gate.send(try await gate.pictures(of: 1))
            try await measure("a look for the next turn, \(what)") { _ = await gate.send(try await gate.pictures(of: 1)) }
        }
        let gate = gate(.kept)
        _ = await gate.send(try await gate.pictures(of: 1))
        var parts = 0
        try await measure("a look for the next turn, one new letter", prepare: { try show(scrolledBy: 0, letter: $0 + 1) }) {
            let sent = await gate.send(try await gate.pictures(of: 1))
            parts += sent.first?.screen.number == 1 ? 0 : 1
        }
        XCTAssertGreaterThan(parts, 5)
    }

    /// Once in a task, when the live view begins. No step waits for it.
    func testReadingTheCamerasPicture() async throws {
        try show(scrolledBy: 0)
        let frame = try XCTUnwrap(feed.newest(of: 1))
        let jpeg = try frame.picture.jpeg(of: frame.display.bounds, pointer: nil)
        try await measure("read a JPEG of the camera") { _ = GrayImage(jpeg: jpeg) }
        let gray = try XCTUnwrap(GrayImage(jpeg: jpeg))
        let given = SentPicture(screen: screens[0], display: 1, part: gray.bounds, gray: gray)
        try await measure("compare it with the first frame") { _ = ScreenGlance(given: given, now: frame) }
    }

    func testAimingAtAPixel() async throws {
        try show(scrolledBy: 0)
        let gate = try await openGate(.kept)
        let listing = TrackedListing(listing: FakeListing(log: CallLog()), sent: gate, frames: feed)
        _ = await gate.send(try await gate.pictures(of: 1))
        let click = HandCommand.click(.pixel(PicturePixel(x: 700, y: 520)))
        let screens = screens
        // The stream says that nothing has changed, or the picture would soon be too old to go by.
        let stayStill = { [feed] (_: Int) in feed.stayStill(at: .now) }
        try await measure("aim at a pixel, nothing moved", prepare: stayStill) { _ = try await listing.aim(click, on: screens) }
        try show(scrolledBy: 40)
        try await measure("aim at a pixel, the page has scrolled", prepare: stayStill) {
            _ = try await listing.aim(click, on: screens)
        }
    }

    /// A row of a list of 80, where the pictures say all there is to know, and where a video beside it takes a second look.
    func testAimingAtARow() async throws {
        let rows = (0..<80).map { row in
            ScreenElement(
                id: ElementID(row + 1), kind: .row, name: "Entry \(row)",
                frame: CGRect(x: 100, y: 60 + Double(row) * 11, width: 700, height: 11)
            )
        }
        let list = ElementList(app: nil, elements: rows)
        let gate = try await openGate(.kept)
        let listing = TrackedListing(listing: FakeListing(log: CallLog(), list: list), sent: gate, frames: feed)
        let click = HandCommand.click(.element(ElementID(40)))
        let screens = screens
        try show(scrolledBy: 0)
        _ = try await listing.read()
        try await measure("aim at a row, nothing moved", prepare: { _ in feed.stayStill(at: .now) }) {
            _ = try await listing.aim(click, on: screens)
        }
        try await measure("aim at a row, something changed beside it", prepare: { try show(scrolledBy: 0, letter: $0) }) {
            _ = try await listing.aim(click, on: screens)
        }
    }
}
