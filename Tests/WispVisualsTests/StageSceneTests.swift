import SwiftUI
import WispCanvas
import XCTest
@testable import WispVisuals

final class StageSceneTests: XCTestCase {
    private func scene(_ answer: String) throws -> StageScene { StageScene(try reel(answer), painters: []) }

    private let moving = """
    @board grid "Shear" -3..3 -2..2
    @put q polygon -2,-1 -1,-1 -1,0 coral
    @put s polygon 0,0 1,0 1,1 0,1 "area 1"
    @put u arrow 1,0 "u"
    @put T matrix 1,1 0,1
    @put h 2 "h"
    @put w arrow T(u) "w"
    @move apply T
    @move run h 1
    """

    func testThePlayEndsOnTheStillInk() throws {
        let answer = moving.replacingOccurrences(of: "@put w arrow T(u) \"w\"\n", with: "")
        let scene = try scene(answer)
        let still = scene.still.flatMap(\.marks).map(\.bounds)
        let end = scene.moving(at: scene.reel.length).map(\.bounds)
        XCTAssertTrue(end.allSatisfy { mark in still.contains { abs($0.minX - mark.minX) < 1e-6 && abs($0.maxY - mark.maxY) < 1e-6 } })
    }

    /// The rule of the owner: a drawing must not change shape by accident. Whatever the next words bring along, all that is there stays.
    func testNothingThatIsThereMovesWhenMoreArrives() throws {
        let answers = [
            "@board plot \"Grow\" -3..3 -2..6\n@put f x^2 \"x^2\"\n@put h 0.5 \"h\"\n@put P 1,f(1) \"P\"\n@put g 4-x \"4-x\"\n@put m f(2)-h \"a longer name\"\n@put k exp(x) \"e^x\"\n"
                + "@put l line P 2,5 \"l\"\n@put j x/2 \"j\"\n@put a area f 0..1 \"A\"\n@move run h 2\n@move slide P -2,4",
            moving + "\n@put o circle 0,0 1.4 \"circle\"\n@put z arrow -1,1 \"z\"\n@move turn u 40",
        ]
        for answer in answers {
            let lines = answer.components(separatedBy: "\n")
            var known: [String: [CGRect]] = [:]
            for count in 2 ... lines.count {
                let scene = try scene(lines.prefix(count).joined(separator: "\nAnd now.\n"))
                let groups = Dictionary(uniqueKeysWithValues: scene.still.map { ($0.id, $0.marks.map(\.bounds)) })
                for (id, bounds) in known where !lines[count - 1].contains("matrix") {
                    let now = try XCTUnwrap(groups[id], id)
                    // Names and numbers that come later may bring rows of their own.
                    XCTAssertTrue(bounds.allSatisfy(now.contains), "\(id) moved at \(lines[count - 1])")
                }
                known = groups.mapValues { $0.filter { !$0.isNull && $0.height < 400 } }.filter { $0.key != "@halos" }
            }
        }
    }

    func testNamesKeepTheirSideWhileTheirThingMoves() throws {
        let scene = try scene("@board sketch \"A\" -3..3 -2..2\n@put P 1,1 \"$P$\"\n@move slide P -2,-1")
        let ways = [0.0, 0.5, 1].map { part -> CGVector in
            let marks = scene.moving(at: part * scene.reel.length)
            return CGVector(dx: marks[1].bounds.midX - marks[0].bounds.midX, dy: marks[1].bounds.midY - marks[0].bounds.midY)
        }
        XCTAssertEqual(ways[0].dx, ways[2].dx, accuracy: 0.01)
        XCTAssertEqual(ways[1].dy, ways[2].dy, accuracy: 0.01)
    }

    func testNothingIsDrawnOffThePaper() throws {
        let scene = try scene("@board plot \"Far\" -1..1 -1..1\n@put f 1/x\n@put c circle 0,0 5\n@put l line -9,-9 9,8\n@put P 7,7 \"P\"\n@put v arrow 0,0 50,1\n@put a area f 0.01..1")
        let room = scene.room.reach.insetBy(dx: -14, dy: -14)
        for mark in scene.still.flatMap(\.marks) where !mark.bounds.isNull { XCTAssertTrue(room.contains(mark.bounds), "\(mark.bounds) is not in \(room)") }
    }

    func testCirclesAreRoundWhereTheyShouldBe() throws {
        for kind in [StageKind.grid, .sketch] {
            let room = StageRoom(Stage(kind: kind), view: StageView(x: 0 ... 10, y: 0 ... 1), paper: StageRoom.paper(for: kind))
            XCTAssertEqual(room.scale.width, room.scale.height)
            XCTAssertTrue(room.x.contains(0) && room.x.contains(10) && room.y.contains(0) && room.y.contains(1))
        }
        let plot = StageRoom(Stage(kind: .plot), view: StageView(x: 0 ... 10, y: 0 ... 1), paper: StageRoom.paper(for: .plot))
        XCTAssertEqual(plot.point(Spot(10, 1)).x, plot.area.maxX, accuracy: 1e-9)
        let spot = plot.spot(plot.point(Spot(3, 0.4)))
        XCTAssertEqual(spot.y, 0.4, accuracy: 1e-12)
    }

    func testAPenStrokeDoesNotTremble() {
        // The same part of the line strays by the same amount, however long the line is just now.
        func strays(_ length: CGFloat) -> [CGFloat] {
            let course = StageStroke.line([.zero, CGPoint(x: length, y: 0)], StageStroke.Grip(wobble: 0.8), seed: "a").course
            return stride(from: 0.02, to: 1, by: 0.02).compactMap { part in
                guard let after = course.firstIndex(where: { $0.x >= length * part }), after > 0 else { return nil }
                let (from, to) = (course[after - 1], course[after])
                return from.y + (to.y - from.y) * (length * part - from.x) / (to.x - from.x)
            }
        }
        for (first, second) in [(400.0, 400.5), (100, 101), (900, 903)] {
            for (a, b) in zip(strays(first), strays(second)) { XCTAssertEqual(a, b, accuracy: 0.02) }
        }
    }

    /// The engine's own stage hand shows the still picture, and at rest it is one picture.
    @MainActor
    func testTheEngineShowsTheStillPicture() throws {
        let scene = try scene(moving)
        let renderer = ImageRenderer(content: InkSceneView(StageStill(scene), size: scene.size, progress: 1))
        XCTAssertEqual(renderer.cgImage?.width, Int(scene.size.width))
        XCTAssertFalse(scene.highlight("u").isEmpty)
    }

    func testTheLayersOfAPlayAreThere() throws {
        let scene = try scene(moving + " \"The number runs\"")
        XCTAssertEqual(scene.size, StageRoom.paper(for: .grid))
        XCTAssertNotNil(scene.back(displayScale: 2))
        XCTAssertNotNil(scene.traces(displayScale: 2))
        XCTAssertEqual([scene.traceStrength(at: 0), scene.traceStrength(at: scene.length)], [1, 0])
        XCTAssertEqual(scene.keyTimes, [0] + scene.reel.beats.map(\.end))
        XCTAssertTrue(scene.caption(at: 0).isEmpty)
        let words = try XCTUnwrap(scene.caption(at: scene.length - 0.1).first)
        XCTAssertTrue(scene.captionFrame.insetBy(dx: -4, dy: -4).contains(words.bounds))
    }
}
