import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

/// What only holds with the changes to the shared types.
final class PlotRoomTests: XCTestCase {
    func testCirclesOnAPlotAreRoundWhereTheViewAllowsIt() {
        for (x, y, isRound) in [(-5.0 ... 5, -5.0 ... 5, true), (-3 ... 3, -2 ... 2, true), (-2.6 ... 6.8, -1.6 ... 1.6, true), (-2 ... 4, -1 ... 5, true), (0 ... 8.5, -1 ... 7, false), (-1 ... 3, -1 ... 7, false), (0 ... 50, 0 ... 40000, false)] {
            let room = brush(x: x, y: y).room
            XCTAssertEqual(abs(room.scale.width - room.scale.height) < 1e-9, isRound, "\(x) \(y)")
            XCTAssertTrue(room.x.lowerBound <= x.lowerBound + 1e-9 && room.x.upperBound >= x.upperBound - 1e-9 && room.y.lowerBound <= y.lowerBound + 1e-9 && room.y.upperBound >= y.upperBound - 1e-9)
        }
    }

    func testAnAxisAlongTheEdgeHasRoomForItsNumbers() {
        for (x, y) in [(0.0 ... 50, 0.0 ... 40000), (90 ... 110, 5 ... 6), (0 ... 4 * .pi, -9 ... 1), (-10 ... -5, -8 ... -2)] {
            let brush = brush(x: x, y: y)
            let room = brush.room, zero = room.point(Spot(max(x.lowerBound, 0), y.contains(0) ? 0 : y.lowerBound))
            for frame in PlotGround(brush).marks.filter(\.isWords).map({ $0.bounds.insetBy(dx: 3, dy: 3) }) {
                XCTAssertTrue(frame.maxX < zero.x || frame.minY > zero.y || x.lowerBound < 0, "\(x) \(y) \(frame)")
            }
        }
    }

    func testALineAcrossTheBoard() throws {
        let scene = try board("l y=2", "k y=x+1", "v x=1.5")
        for (id, spot) in [("l", Spot(-3, 2)), ("v", Spot(1.5, -2))] {
            XCTAssertLessThan(try XCTUnwrap(scene.ink(id).flatMap(\.course).map { $0.distance(to: scene.room.point(spot)) }.min()), 6, id)
        }
    }

    /// The rule of the owner: whatever the next words bring along, all that is there stays.
    func testNothingThatIsThereMovesWhenMoreArrives() throws {
        let lines = ["@board plot \"Grow\" -3..3 -2..6", "@put f x^2 \"x^2\"", "@put P 1,f(1) \"P\"", "@put a area f 0..1 \"A\"", "@put g 1/x \"1/x\"", "@put q x^2+y^2=4 \"circle\"", "@put b bars f 1..2 4 \"bars\"", "@put F y,-x \"field\"", "@put c cos(t),sin(t) 0..2pi \"round\""]
        var known: [String: [CGRect]] = [:]
        for count in 2 ... lines.count {
            let scene = try stageScene(lines.prefix(count).joined(separator: "\nAnd now.\n"))
            let groups = Dictionary(uniqueKeysWithValues: scene.still.map { ($0.id, $0.marks.map(\.bounds)) })
            for (id, bounds) in known where id != "@halos" { XCTAssertEqual(groups[id], bounds, "\(id) moved at \(lines[count - 1])") }
            known = groups
        }
    }

    func testNoNameLiesOnTheAxesOrTheirNumbers() throws {
        for things in [["f sin(x)/x \"$\\\\frac{\\\\sin x}{x}$\""], ["f x \"a longer name\""], ["f 0.2 *x \"flat\""], ["q x^2+y^2=1 \"circle\""], ["c cos(2t)cos(t),cos(2t)sin(t) 0..2pi \"rose\""]] {
            let scene = try stageScene("@board plot \"A\" -4..4 -3..3\n" + things.map { "@put " + $0 }.joined(separator: "\n"))
            let names = scene.still.filter { $0.id.hasPrefix("@name") }.flatMap(\.marks).map { $0.bounds.insetBy(dx: 3, dy: 3) }
            let ground = PlotGround(scene.brush).marks
            XCTAssertEqual(names.count, 1)
            for name in names {
                XCTAssertFalse(ground.filter(\.isWords).contains { $0.bounds.insetBy(dx: 3, dy: 3).intersects(name) }, "\(things)")
                XCTAssertFalse(ground.flatMap(\.course).contains(where: name.contains), "\(things)")
            }
        }
    }
}
