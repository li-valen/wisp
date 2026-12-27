import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// How many picture tokens the gate saves. The tasks are made up, the sizes are those of a 14-inch MacBook Pro.
///
///     LIVEWATCH_MEASURE=1 swift test -c release -Xswiftc -enable-testing --filter SendSavingsTests
///
/// prints the table and the times.
final class SendSavingsTests: XCTestCase {
    /// What is new at each look after the first one. An empty list: the screen looks the same.
    private struct Work {
        let name: String
        let looks: [[PixelRect]]
    }

    private struct Tokens: Equatable {
        /// A whole picture at each look, as without the gate.
        let always: Int
        let gate: Int
        let withOverview: Int
    }

    private static let display = LiveDisplay(
        id: 1, pixelWidth: 1596, pixelHeight: 1036, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)
    )
    private static let isMeasuring = ProcessInfo.processInfo.environment["LIVEWATCH_MEASURE"] == "1"
    private let clock = VirtualClock()

    private static func box(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> PixelRect {
        PixelRect(x: x, y: y, width: width, height: height)
    }

    private static let list = Work(name: "list in Notes", looks: [
        [box(260, 130, 1060, 690)],  // the window opens
        [box(270, 200, 310, 60), box(590, 180, 700, 60)],  // a new note
        [box(270, 200, 310, 60), box(590, 190, 300, 90)],  // three lines
        [],
    ])
    private static let form = Work(name: "form on a page", looks: [
        [box(100, 60, 1400, 940)],  // the page
        [box(500, 300, 420, 44)], [box(500, 300, 420, 104)], [box(500, 360, 420, 104)],  // three fields
        [box(500, 430, 420, 260)], [box(500, 430, 420, 260)],  // a menu, open and closed
        [box(500, 700, 200, 30)],  // a tick
        [box(100, 60, 1400, 940)],  // the next page
    ])
    private static let settings = Work(name: "a switch in Settings", looks: [
        [box(420, 180, 760, 620)],  // the window opens
        [box(420, 180, 760, 620)],  // another pane
        [box(1100, 340, 44, 26)],  // the switch
        [box(640, 400, 320, 220)],  // a question
        [box(640, 400, 320, 220)],  // answered
    ])
    private static let reading = Work(
        name: "scrolling a long page", looks: Array(repeating: [box(100, 140, 1400, 860)], count: 5)
    )
    private static let waiting = Work(name: "waiting for a download", looks: [[], [], [box(700, 500, 220, 12)], []])
    private static let clockwork = Work(
        name: "typing below a clock with seconds",
        looks: (1...5).map { [box(1480, 6, 90, 16), box(300, 700, 60 * $0, 20)] }
    )

    /// Claude reads a picture in squares of 28 pixels, one token each: see `ImageSizing` in Wisp.
    private func tokens(_ pictures: [HandsPicture]) -> Int {
        pictures.reduce(0) { $0 + ($1.screen.pixelWidth + 27) / 28 * (($1.screen.pixelHeight + 27) / 28) }
    }

    private func looks(_ work: Work, overview: Bool) async throws -> [[HandsPicture]] {
        let feed = FakeFeed(displays: [Self.display])
        let told = SendGateScene.Told()
        let gate = SendGate(frames: feed, comparing: told, memory: .kept, overview: overview, clock: clock) { .zero }
        let gray = try XCTUnwrap(GrayImage(width: 1596, height: 1036, bytes: [UInt8](repeating: 9, count: 1596 * 1036)))
        feed.show(gray, on: Self.display, at: clock.now)
        var all = [try await gate.pictures(of: nil)]
        for areas in work.looks {
            told.areas = areas
            all.append(try await gate.pictures(of: 1))
        }
        return all
    }

    private func count(_ work: Work) async throws -> Tokens {
        let gate = try await looks(work, overview: false)
        let overview = try await looks(work, overview: true)
        return Tokens(
            always: tokens(gate[0]) * gate.count, gate: gate.map(tokens).reduce(0, +),
            withOverview: overview.map(tokens).reduce(0, +)
        )
    }

    /// The exact numbers, so that a change of the rule shows what it costs. All together the gate saves 39 percent, and 37
    /// with overviews. Scrolling, and a clock with seconds far from the work, save nothing.
    func testTokensOfMadeUpTasks() async throws {
        let expected: [(work: Work, tokens: Tokens)] = [
            (Self.list, Tokens(always: 10_545, gate: 4_673, withOverview: 4_973)),
            (Self.form, Tokens(always: 18_981, gate: 9_118, withOverview: 9_868)),
            (Self.settings, Tokens(always: 12_654, gate: 5_953, withOverview: 6_553)),
            (Self.reading, Tokens(always: 12_654, gate: 12_654, withOverview: 12_654)),
            (Self.waiting, Tokens(always: 10_545, gate: 2_186, withOverview: 2_336)),
            (Self.clockwork, Tokens(always: 12_654, gate: 12_654, withOverview: 12_654)),
        ]
        for (work, tokens) in expected {
            let counted = try await count(work)
            report("\(work.name): \(counted.always) whole, \(counted.gate) gate, \(counted.withOverview) with overview")
            XCTAssertEqual(counted, tokens, work.name)
        }
    }

    func testTokensOfTheKindsOfPicture() async throws {
        let letter = Work(name: "one letter", looks: [[Self.box(700, 400, 8, 10)]])
        let pictures = try await looks(letter, overview: true)
        XCTAssertEqual(pictures[0].map { tokens([$0]) }, [2109])
        XCTAssertEqual(pictures[1].map { tokens([$0]) }, [70, 150])
    }

    /// Everything SendGate itself does, without the comparison and the JPEG of the capture's buffer.
    func testTimeOfTheGateItself() async throws {
        try XCTSkipUnless(Self.isMeasuring, "only when measuring")
        let part = Work(name: "part", looks: Array(repeating: [Self.box(300, 300, 700, 500)], count: 4))
        for overview in [false, true] {
            let feed = FakeFeed(displays: [Self.display])
            let told = SendGateScene.Told()
            let gate = SendGate(frames: feed, comparing: told, memory: .kept, overview: overview, clock: clock) { .zero }
            let frame = feed.show(.speckled(width: 1596, height: 1036), on: Self.display, at: clock.now)
            var times: [Duration] = []
            for _ in 0..<50 {
                await gate.begin(with: [frame], pointer: .zero)
                told.areas = part.looks[0]
                let start = ContinuousClock.now
                _ = try await gate.pictures(of: 1)
                times.append(start.duration(to: .now))
            }
            times.sort()
            report("a part of 780 x 580, overview \(overview): \(times[25]) in the middle, \(times[47]) at worst but two")
        }
    }

    private func report(_ line: String) {
        if Self.isMeasuring { print("MEASURED \(line)") }
    }
}
