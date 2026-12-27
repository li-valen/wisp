import CoreVideo
import LiveWatchCore
import XCTest

/// What watching the screen costs, and how soon Wisp knows of a change. Run it with `scripts/bench.sh`.
///
/// Simulated: the pictures are drawn in memory. What macOS itself needs to capture and scale the screen, and how late it hands a
/// picture over, is not in any of these numbers.
///
/// The script sets CHANGE_WATCH and TARGET_FOLLOWER for the parts that are there. Without them only the copying is measured.
final class WatchBench: XCTestCase {
    private static let sizes = [BenchSize.native, .planned]
    private static let seconds = 3
    private static let rounds = 3

    override func setUpWithError() throws { try BenchMeter.skipUnlessAsked() }

    func testTimePerPicture() throws {
        for size in Self.sizes {
            for scene in BenchScene.allCases {
                let buffers = try BenchPictures(scene, size: size).buffers
                let (old, new) = (BenchPictures.gray(buffers[0]), BenchPictures.gray(buffers[1]))
                if scene == .still {
                    let copying = BenchMeter.times(100) { _ = BenchPictures.gray(buffers[0]) }
                    BenchMeter.report("copy the brightness, \(size.width) x \(size.height)", copying.text("ms"))
                }
                #if CHANGE_WATCH
                let comparing = PictureDiff()
                let times = BenchMeter.times(100) { _ = comparing.areas(from: old, to: new) }
                BenchMeter.report("compare, \(size.width) x \(size.height), \(scene.rawValue)", times.text("ms"))
                #else
                XCTAssertEqual(old.bounds, new.bounds)
                #endif
            }
        }
    }

    func testCostWhileItMoves() async throws {
        for size in Self.sizes {
            for scene in BenchScene.allCases where scene != .still {
                let pictures = try BenchPictures(scene, size: size)
                for parts in BenchParts.available {
                    let shares = try await rounds { try await self.run(parts, size, showing: pictures).share }
                    BenchMeter.report("\(parts.rawValue), \(size.name), \(scene.rawValue)", shares.text("% of a core", digits: 1))
                }
            }
        }
    }

    /// macOS says 60 times a second that nothing changed. It may also say nothing at all, which costs nothing.
    func testIdleCost() async throws {
        let nothing = try await rounds {
            try await BenchMeter.share { try await Task.sleep(for: .seconds(Self.seconds)) }
        }
        BenchMeter.report("the test itself, doing nothing", nothing.text("% of a core", digits: 2))
        for size in Self.sizes {
            let pictures = try BenchPictures(.still, size: size)
            for parts in BenchParts.available {
                let shares = try await rounds { try await self.run(parts, size, showing: pictures, isStill: true).share }
                BenchMeter.report("\(parts.rawValue), \(size.name), idle", shares.text("% of a core", digits: 2))
            }
        }
    }

    /// The most that is held at once, the newest picture included. The five buffers of the stream are not in it: 45 MB at full
    /// size, 12 as planned.
    func testMemory() async throws {
        for size in Self.sizes {
            let pictures = try BenchPictures(.scrolling, size: size)
                for parts in BenchParts.available {
                let before = BenchMeter.memoryInUse()
                let held = try await rounds { try await self.run(parts, size, showing: pictures).mostMemory }
                BenchMeter.report("\(parts.rawValue), \(size.name), memory", held.text("MB held", digits: 1))
                let left = Double(BenchMeter.memoryInUse() - before) / 1e6
                XCTAssertLessThan(left, 1, "MB are still held after the feed has ended")
            }
        }
    }

    #if CHANGE_WATCH
    /// From the moment a picture is handed over to the moment `appearance` answers, the copying included.
    func testTimeFromChangeToSignal() async throws {
        for size in Self.sizes {
            for scene in [BenchScene.typing, .scrolling] {
                let buffers = try BenchPictures(scene, size: size).buffers
                let feed = BenchFeed(size: size)
                feed.show(BenchPictures.gray(buffers[0]), at: .now)
                let changes = ChangeWatch(frames: feed, comparing: PictureDiff())
                await changes.begin()
                var times: [Double] = []
                for trial in 1...60 {
                    times.append(try await signalTime(showing: buffers[trial % buffers.count], in: feed, to: changes))
                }
                feed.end()
                BenchMeter.report(
                    "change to signal, \(size.width) x \(size.height), \(scene.rawValue)", BenchNumbers(times).text("ms")
                )
            }
        }
    }

    private func signalTime(
        showing buffer: CVPixelBuffer, in feed: BenchFeed, to changes: ChangeWatch
    ) async throws -> Double {
        let step = ContinuousClock.now
        async let signal = changes.appearance(since: step, until: step + .seconds(2))
        try await Task.sleep(for: .milliseconds(40))  // it waits by now
        let change = ContinuousClock.now
        feed.show(BenchPictures.gray(buffer), at: change)
        let isSeen = try await signal != nil
        let time = change.duration(to: .now).milliseconds
        XCTAssertTrue(isSeen, "the change was missed")
        return time
    }
    #endif

    // MARK: - Runs

    private func rounds(_ run: () async throws -> Double) async throws -> BenchNumbers {
        var values: [Double] = []
        for _ in 0..<Self.rounds { values.append(try await run()) }
        return BenchNumbers(values)
    }

    /// `share` is processor time of all threads, in percent of one core. `mostMemory` is in MB, on top of what there was.
    private func run(
        _ parts: BenchParts, _ size: BenchSize, showing pictures: BenchPictures, isStill: Bool = false
    ) async throws -> (share: Double, mostMemory: Double) {
        let before = BenchMeter.memoryInUse()
        var most = before
        let feed = BenchFeed(size: size)
        feed.show(BenchPictures.gray(pictures.buffers[0]), at: .now)
        let work = await parts.start(on: feed)
        let share = try await BenchMeter.share {
            let start = ContinuousClock.now
            for number in 1...(Self.seconds * size.updates) {
                let moment = start + .seconds(1) * number / size.updates
                try await Task.sleep(until: moment, tolerance: .zero, clock: .continuous)
                if isStill {
                    feed.stayStill(at: moment)
                } else {
                    feed.show(BenchPictures.gray(pictures.buffers[number % pictures.buffers.count]), at: moment)
                    most = max(most, BenchMeter.memoryInUse())
                }
            }
        }
        feed.end()
        await letGo(work)
        return (share, Double(most - before) / 1e6)
    }

    /// The parts let go of their pictures a moment after the feed has ended, and the next run must not count them.
    private func letGo(_ work: consuming [any Sendable]) async {
        _ = consume work
        do { try await Task.sleep(for: .milliseconds(200)) } catch { XCTFail("cancelled: \(error)") }
    }
}

/// What runs all the time while the feed is on. The other parts work only when they are asked.
enum BenchParts: String {
    case copying = "copying only"
    case watching = "with ChangeWatch"
    case following = "with ChangeWatch and a label that follows"

    static var available: [BenchParts] {
        #if CHANGE_WATCH && TARGET_FOLLOWER
        return [.copying, .watching, .following]
        #elseif CHANGE_WATCH
        return [.copying, .watching]
        #else
        return [.copying]
        #endif
    }

    /// Keep what it returns until the run is over.
    func start(on feed: BenchFeed) async -> [any Sendable] {
        var work: [any Sendable] = []
        #if CHANGE_WATCH
        if self != .copying {
            let changes = ChangeWatch(frames: feed, comparing: PictureDiff())
            await changes.begin()
            work.append(changes)
        }
        #endif
        #if TARGET_FOLLOWER
        if self == .following, let frame = feed.newest(of: 1) {
            let button = PixelRect(x: 600, y: 480, width: 120, height: 28)
            let places = TargetFollower(frames: feed).follow(button, from: frame)
            work.append(Task { for await _ in places {} })
        }
        #endif
        return work
    }
}

extension BenchMeter {
    /// Processor time in percent of one core while the work runs.
    static func share(_ work: () async throws -> Void) async throws -> Double {
        let (cpu, start) = (cpuTime(), ContinuousClock.now)
        try await work()
        return (cpuTime() - cpu) / start.duration(to: .now) * 100
    }
}
