import LiveWatchCore
import XCTest

/// The bench has to measure what it says. These run with all the other tests; the bench itself does not.
final class BenchToolsTests: XCTestCase {
    private let size = BenchSize(name: "small", width: 320, height: 200, updates: 60)

    func testEachSceneChangesAsMuchAsItSays() throws {
        for scene in BenchScene.allCases {
            let grays = try BenchPictures(scene, size: size).buffers.map(BenchPictures.gray)
            let changes = zip(grays, grays.dropFirst()).map { old, new in
                Double(zip(old.bytes, new.bytes).filter { $0 != $1 }.count) / Double(old.bytes.count)
            }
            let (least, most) = (try XCTUnwrap(changes.min()), try XCTUnwrap(changes.max()))
            switch scene {
            case .still: XCTAssertEqual(most, 0)
            case .typing: XCTAssert(least > 0 && most < 0.01, "\(least), \(most)")
            case .video: XCTAssert(least > 0.05 && most < 0.5, "\(least), \(most)")
            case .scrolling: XCTAssert(least > 0.2, "\(least)")
            }
        }
    }

    func testTheGrayPictureIsTheBrightnessOfTheBufferRowByRow() throws {
        let odd = BenchSize(name: "odd", width: 322, height: 200, updates: 60)  // the rows of the buffer are longer than that
        let gray = BenchPictures.gray(try XCTUnwrap(BenchPictures(.still, size: odd).buffers.first))
        XCTAssertEqual(gray.bounds, PixelRect(x: 0, y: 0, width: 322, height: 200))
        XCTAssertEqual(gray, BenchPictures.page(width: 322, height: 200, scrolledBy: 0))
    }

    func testAReaderOfTheBenchFeedGetsTheNewestAndMissesTheRest() async throws {
        let feed = BenchFeed(size: size)
        let gray = BenchPictures.page(width: size.width, height: size.height, scrolledBy: 0)
        for _ in 1...3 { feed.show(gray, at: .now) }
        let arrivals = feed.arrivals(of: 1)
        feed.show(gray, at: .now)
        feed.show(gray, at: .now)
        feed.end()
        var serials: [Int] = []
        for await frame in arrivals { serials.append(frame.serial) }
        XCTAssertEqual(serials, [5])
        XCTAssertNil(feed.newest(of: 1))
    }

    func testNumbers() {
        let numbers = BenchNumbers([5, 1, 3, 2, 4])
        XCTAssertEqual([numbers.low, numbers.median, numbers.high], [1, 3, 5])
        XCTAssertEqual(BenchNumbers((1...100).map(Double.init)).percentile(95), 95)
    }

    func testTheMeterSeesWorkAndMemory() throws {
        try XCTSkipIf(BenchMeter.memoryInUse() == 0, "the memory of a sanitizer does not count what is in use")
        let (before, memory) = (BenchMeter.cpuTime(), BenchMeter.memoryInUse())
        let block = [UInt8](repeating: 7, count: 40_000_000)
        XCTAssertEqual(Double(BenchMeter.memoryInUse() - memory), 40e6, accuracy: 2e6)
        XCTAssertGreaterThan(BenchMeter.cpuTime(), before)
        XCTAssertEqual(block.count, 40_000_000)
    }
}
