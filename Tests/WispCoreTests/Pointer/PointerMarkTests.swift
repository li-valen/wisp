import CoreGraphics
import XCTest
@testable import WispCore

/// Which ways of the pointer mark something, and which mean nothing.
final class PointerMarkTests: XCTestCase {
    private struct Way {
        let name: String
        let samples: [PointerSample]
        /// What is marked: nothing, a loop around this box, or a line along it.
        var loop: CGRect?
        var line: ClosedRange<CGFloat>?
    }

    private static let icon = CGRect(x: 300, y: 400, width: 32, height: 30), photo = CGRect(x: 300, y: 300, width: 260, height: 220)
    private static let words = CGRect(x: 300, y: 400, width: 340, height: 34), column = CGRect(x: 300, y: 200, width: 60, height: 380)

    private static func hand(_ line: [CGPoint], _ seconds: Double) -> [PointerSample] { HandPath.along(line, seconds: seconds) }

    private static func path(_ places: (CGFloat, CGFloat)...) -> [CGPoint] { places.map { CGPoint(x: $0.0, y: $0.1) } }

    private static let tailed: [CGPoint] = [
        path((120, 180), (200, 300)), HandPath.oval(photo, from: 200, sweep: 356), path((180, 420), (90, 640)),
    ].flatMap { $0 }
    private static let resting: [PointerSample] = (0 ..< 600).map { step in
        let tremble = (step % 3, step / 7 % 2)
        return PointerSample(CGPoint(x: 500 + tremble.0, y: 400 + tremble.1), at: Double(step) / 60)
    }

    private static let marking: [Way] = [
        Way(name: "a circle to the left", samples: hand(HandPath.oval(photo), 1.2), loop: photo),
        Way(name: "a circle to the right", samples: hand(HandPath.oval(photo, clockwise: true), 1.2), loop: photo),
        Way(name: "a small circle", samples: hand(HandPath.oval(icon), 0.5), loop: icon),
        Way(name: "a hasty circle", samples: hand(HandPath.oval(photo, sweep: 340, clockwise: true, off: 0.12, lumps: 0.06), 0.4), loop: photo),
        Way(name: "a careful circle", samples: hand(HandPath.oval(photo, off: 0, lumps: 0.02), 3.6), loop: photo),
        Way(name: "an oval around words", samples: hand(HandPath.oval(words, from: 180, clockwise: true), 1.4), loop: words),
        Way(name: "a tall oval", samples: hand(HandPath.oval(column), 1.5), loop: column),
        Way(name: "a rounded box", samples: hand(HandPath.roundedBox(photo, radius: 30), 1.8), loop: photo),
        Way(name: "a rounded box from its corner", samples: hand(HandPath.roundedBox(photo, radius: 30, start: 0), 1.8), loop: photo),
        Way(name: "a loop that runs on", samples: hand(HandPath.oval(photo, sweep: 410), 1.4), loop: photo),
        Way(name: "a loop with a tail at both ends", samples: hand(tailed, 2.2), loop: photo),
        Way(name: "twice around the same thing", samples: hand(HandPath.oval(photo, sweep: 720, off: 0.05, lumps: 0.02), 2.4), loop: photo),
        Way(name: "a scrub under a line", samples: hand(HandPath.scrub(from: CGPoint(x: 300, y: 400), width: 220, passes: 4, rise: -1), 1.4), line: 300 ... 520),
        Way(name: "a long scrub", samples: hand(HandPath.scrub(from: CGPoint(x: 300, y: 400), width: 420, passes: 6), 2.4), line: 300 ... 720),
        Way(name: "a short scrub", samples: hand(HandPath.scrub(from: CGPoint(x: 300, y: 400), width: 72, passes: 5), 1), line: 300 ... 372),
    ]

    private static let meaningless: [Way] = [
        Way(name: "a straight move", samples: hand(path((100, 100), (900, 520)), 0.7)),
        Way(name: "an L", samples: hand(path((100, 600), (100, 200), (600, 200)), 1.2)),
        Way(name: "zigzags across the screen", samples: hand(HandPath.scrub(from: CGPoint(x: 100, y: 700), width: 900, passes: 7, rise: -70), 4)),
        Way(name: "reading four lines along", samples: hand(HandPath.scrub(from: CGPoint(x: 100, y: 700), width: 500, passes: 7, rise: -14), 4)),
        Way(name: "a slow half circle", samples: hand(HandPath.oval(photo, sweep: 180), 3)),
        Way(name: "three quarters of a circle", samples: hand(HandPath.oval(photo, sweep: 270), 1.2)),
        Way(name: "a slow circle, a wander", samples: hand(HandPath.oval(icon, sweep: 356), 4)),
        Way(name: "a circle that is too small", samples: hand(HandPath.oval(CGRect(x: 0, y: 0, width: 18, height: 18)), 0.5)),
        Way(name: "there and back once", samples: hand(HandPath.scrub(from: CGPoint(x: 300, y: 400), width: 300, passes: 2), 0.9)),
        Way(name: "between three things", samples: hand(path((200, 200), (600, 240), (380, 600), (210, 205)), 1.6)),
        Way(name: "a hand that rests", samples: resting),
        Way(name: "nothing", samples: []),
        Way(name: "one place", samples: [PointerSample(.zero, at: 0)]),
    ]

    func testLoopsAndScrubsCount() throws {
        for way in Self.marking {
            let marks = PointerMarkFinder.marks(in: way.samples)
            XCTAssertEqual(marks.count, 1, way.name)
            guard let mark = marks.first else { continue }
            if let loop = way.loop {
                XCTAssertEqual(mark.shape, .loop, way.name)
                let slack = max(loop.width, loop.height) * 0.12 + 4
                for side in [\CGRect.minX, \.maxX, \.minY, \.maxY] { XCTAssertEqual(mark.frame[keyPath: side], loop[keyPath: side], accuracy: slack, way.name) }
                XCTAssertTrue(mark.covers(CGPoint(x: loop.midX, y: loop.midY)), way.name)
                XCTAssertFalse(mark.covers(CGPoint(x: loop.minX - 40, y: loop.midY)), way.name)
            }
            if let line = way.line {
                XCTAssertEqual(mark.shape, .line, way.name)
                XCTAssertEqual(mark.frame.minX, line.lowerBound, accuracy: 6, way.name)
                XCTAssertEqual(mark.frame.maxX, line.upperBound, accuracy: 6, way.name)
                // The words stand on the scrub, or it goes through them.
                XCTAssertTrue(mark.covers(CGPoint(x: line.lowerBound + 30, y: 410)), way.name)
                XCTAssertLessThan(mark.frame.height, 30, way.name)
            }
        }
    }

    func testEverythingElseDoesNot() {
        for way in Self.meaningless { XCTAssertEqual(PointerMarkFinder.marks(in: way.samples), [], way.name) }
    }

    func testTheSameWayCountsInAMirrorAndAnywhereOnTheDesktop() {
        for way in Self.marking + Self.meaningless {
            let moved = way.samples.map { PointerSample(CGPoint(x: 2600 - $0.place.x, y: $0.place.y - 1400), at: $0.time + 9000) }
            XCTAssertEqual(PointerMarkFinder.marks(in: moved).count, PointerMarkFinder.marks(in: way.samples).count, way.name)
        }
    }

    func testAMarkComesBackSoonAfterItCloses() throws {
        let loop = HandPath.along(HandPath.oval(Self.photo, sweep: 352), seconds: 1.2)
        let end = try XCTUnwrap(loop.last)
        // The hand stays where it is.
        let samples = loop + (1 ... 30).map { PointerSample(end.place, at: end.time + Double($0) / HandPath.rate) }
        var finder = PointerMarkFinder()
        let found = samples.first { finder.feed($0) != nil }
        XCTAssertLessThan(try XCTUnwrap(found).time - end.time, 0.2)
        XCTAssertNil(finder.finish(), "It counts once")
    }

    func testLettingGoRightAfterALoopStillCounts() {
        let loop = HandPath.along(HandPath.oval(Self.photo, sweep: 352), seconds: 1.2)
        var finder = PointerMarkFinder()
        XCTAssertEqual(loop.compactMap { finder.feed($0) }, [])
        XCTAssertNotNil(finder.finish())
    }

    func testTheCalmLineStaysAroundTheSamePlace() throws {
        for way in Self.marking where way.loop != nil {
            let mark = try XCTUnwrap(PointerMarkFinder.marks(in: way.samples).first)
            let calm = mark.calmLine
            for side in [\CGRect.minX, \.maxX, \.minY, \.maxY] { XCTAssertEqual(calm.bounds[keyPath: side], mark.frame[keyPath: side], accuracy: 9, way.name) }
            let steps = zip(calm, calm.dropFirst() + calm.prefix(1)).map { $0.gap(to: $1) }
            XCTAssertLessThan(steps.max() ?? 99, 9, "No gap is left: \(way.name)")
        }
    }

    // MARK: Several marks

    private func loops(_ count: Int) -> [PointerSample] {
        (0 ..< count).flatMap { index in
            let box = Self.icon.offsetBy(dx: CGFloat(index) * 200, dy: 0).insetBy(dx: -14, dy: -14)
            return HandPath.along(HandPath.oval(box, clockwise: index % 2 == 0), seconds: 0.7, from: Double(index) * 1.4, seed: UInt64(index + 1))
        }
    }

    func testMarksKeepTheirOrderAndAFourthReplacesTheOldest() {
        XCTAssertEqual(PointerMarkFinder.marks(in: loops(2)).map { ($0.frame.midX / 200).rounded(.down) }, [1, 2])
        XCTAssertEqual(PointerMarkFinder.marks(in: loops(4)).map { ($0.frame.midX / 200).rounded(.down) }, [2, 3, 4])
    }

    func testThinningKeepsTheEndsOfEveryStep() {
        let samples = [(0, 0), (1, 0), (2, 1), (4, 0), (5, 0), (9, 0)].enumerated().map { PointerSample(CGPoint(x: $1.0, y: $1.1), at: Double($0)) }
        XCTAssertEqual(PointerPath(thinning: samples).points, Self.path((0, 0), (4, 0), (9, 0)))
    }

    // MARK: Chance

    /// Half of these hands move without a rest, some of them briskly for the whole time.
    func testAThousandRandomWalksMarkNextToNothing() {
        let kinds = RandomWalk.allCases
        let marks = (0 ..< 1000).flatMap { number -> [PointerMark] in
            PointerMarkFinder.marks(in: kinds[number % kinds.count].samples(seconds: 5, seed: UInt64(number)))
        }
        XCTAssertLessThanOrEqual(marks.count, 5)
    }

    func testCarelessHandsAreUnderstood() {
        var (tried, understood) = (0, 0)
        for box in [Self.icon, Self.photo, Self.words, Self.column] {
            for seed in 1 ... 100 as ClosedRange<UInt64> {
                var dice = Dice(seed)
                let line = HandPath.oval(
                    box, from: dice.between(0, 360), sweep: dice.between(335, 400), clockwise: seed % 2 == 0,
                    off: dice.between(-0.1, 0.1), lumps: dice.between(0, 0.08)
                )
                let seconds = Double(dice.between(0.5, 1) + line.length / 900)
                tried += 1
                understood += PointerMarkFinder.marks(in: HandPath.along(line, seconds: seconds, seed: seed)).count == 1 ? 1 : 0
            }
        }
        XCTAssertGreaterThan(Double(understood) / Double(tried), 0.95, "\(understood) of \(tried)")
    }

    func testTenSecondsTakeNextToNoTime() {
        let samples = loops(7)
        let took = (0 ..< 10).map { _ in ContinuousClock().measure { _ = PointerMarkFinder.marks(in: samples) } }.min() ?? .zero
        #if DEBUG
        XCTAssertLessThan(took, .milliseconds(60))
        #else
        XCTAssertLessThan(took, .milliseconds(2))
        #endif
    }
}
