import CoreGraphics
import WispCanvas
import WispVisuals
import XCTest
@testable import WispLinear

final class WrittenDrawingTests: XCTestCase {
    private let words = [
        "(1,2,3)(4,5)", "(1,2)(2,3)(3,4)", "(1,9)(2,8)(3,7)", "(1,2)", "z6", "z12/4", "z24/2", "z24/12", "z7/1", "d3", "d4", "d6", "d4/r2", "s\\d4", "d6/r3", "s3", "s4", "a4", "s3/(1,2)",
        "s4/v4", "s4/a4", "s4/(1,2)", "a4\\s4", "space:u(1,2,1)", "space:u(1,2,1)v(0,1,2)span(u,v)", "space:u(1,1,0)v(2,2,0)span(u,v)", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)",
        "space:[1,0,1;0,1,1]", "space:[0,0,1;1,0,0;0,1,0]", "space:[2,0,0;0,1,0;0,0,-1]", "space:[0,0,0;0,0,0;0,0,0]", "space:[1,1,1;1,1,1;1,1,1]v(1,0,0)", "space:a(30,10,20)b(-10,40,5)",
        "space:u(0,0,2)", "space:u(0.02,0.01,0.03)", "space:u(0,0,0)", "space:[1,2,3;4,5,6;7,8,9]",
    ]

    private func box(_ marks: [InkMark]) -> CGRect { marks.map(\.bounds).filter { !$0.isNull }.reduce(CGRect.null) { $0.union($1) } }

    func testEveryPictureStaysOnThePaper() throws {
        for word in words {
            let scene = try stamped(word)
            let ink = box(try scene.ink("s"))
            XCTAssertFalse(ink.isNull, word)
            XCTAssertTrue(scene.room.area.insetBy(dx: -6, dy: -6).contains(ink), "\(word): \(ink) in \(scene.room.area)")
            XCTAssertGreaterThan(ink.height, 60, word)
        }
    }

    /// Whatever the prompt shows has to work as it stands there.
    func testWhatIsTaughtIsDrawn() throws {
        for word in ["d4/r2", "(1,2,3)", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)"] {
            XCTAssertTrue(try XCTUnwrap(StagePrompt.hint(for: "permutation groups in space")).contains(word), word)
            XCTAssertFalse(word.contains(" "), word)
            XCTAssertGreaterThan(try stamped(word).ink("s").count, 10, word)
        }
    }

    /// Also when somebody after it has a place for the name of every stamp.
    func testItsNameStandsBesideItAndNotOnIt() throws {
        struct Middle: StagePainter {
            func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
            func labelPlaces(_: Figure, _: Brush) -> [Spot]? { [.origin] }
        }
        for word in ["d4/s", "(1,2,3)", "z12/4"] {
            let answer = "@board sketch \"A\" -4..4 -2.8..2.6\n@put s stamp \(word) 0,0 4.8 \"gH\""
            let scene = StageScene(try reel(answer), painters: [WrittenPainter(), Middle()])
            let name = try XCTUnwrap(scene.still.first { $0.id == "@name s" }?.marks.first).bounds
            XCTAssertFalse(box(try scene.ink("s").filter { !$0.isWords }).insetBy(dx: 8, dy: 8).intersects(name), word)
        }
    }

    /// The usual pair on one board: neither leaves the paper, lies on the other or gets too small to read, whatever size was asked for.
    func testTwoOfThemShareThePaper() throws {
        let boards = [
            "0..12 0..7\n@put a stamp d4/r 3,3.5 2 \"G\"\n@put b stamp z2 9,3.5 2", "-5..5 -3..3\n@put a stamp d4/s -2.5,0 4\n@put b stamp s\\d4 2.5,0 4",
            "-4..4 -3..3\n@put a stamp s4/v4 -2,0 6\n@put b stamp space:u(1,2,1) 2,0 1",
        ]
        for board in boards {
            let reel = try reel("@board sketch \"Two\" " + board), painter = WrittenPainter(reel)
            let scene = StageScene(reel, painters: [painter])
            let frames = try ["a", "b"].map { try XCTUnwrap(painter.frame(of: try XCTUnwrap(reel.still.figure($0)), in: scene.room)) }
            XCTAssertFalse(frames[0].insetBy(dx: -10, dy: 0).intersects(frames[1]), board)
            for (id, frame) in zip(["a", "b"], frames) {
                let ink = box(try XCTUnwrap(painter.marks(try XCTUnwrap(reel.still.figure(id)), scene.brush)))
                XCTAssertTrue(scene.room.reach.contains(ink), "\(id) \(ink)")
                XCTAssertTrue(frame.insetBy(dx: -8, dy: -8).contains(ink), "\(id) \(ink) is not in \(frame)")
                XCTAssertGreaterThan(frame.width, 120, board)
            }
        }
    }

    /// Alone on a sketch it may have all of the paper. Projected to the floor at the size that is taught, nobody could read it otherwise.
    func testOneAloneFillsThePaper() throws {
        for word in ["space:[1,0,0;0,1,0;0,0,0]b(1,2,2)", "d4", "(1,2,3)"] {
            let reel = try reel("@board sketch \"One\" -4..4 -3..3\n@put s stamp \(word) 1,1 2"), painter = WrittenPainter(reel)
            let scene = StageScene(reel, painters: [painter])
            let ink = box(try XCTUnwrap(painter.marks(try XCTUnwrap(reel.still.figure("s")), scene.brush)))
            XCTAssertGreaterThan(ink.height, scene.room.area.height * 0.6, word)
            XCTAssertEqual(ink.midX, scene.room.area.midX, accuracy: 60, word)
        }
    }

    /// A group that nobody knows is no box with a code in it.
    func testAnUnknownGroupIsReportedAndNotDrawn() throws {
        for word in ["s5", "z30", "d4/x", "q16", "gl2", "space:[1,2]", "(1,2,2)"] {
            let scene = StageScene(try reel("@board sketch \"A\" -4..4 -3..3\n@put s stamp \(word) 0,0 3"), painters: [WrittenPainter()])
            XCTAssertEqual(scene.problems.map(\.id), ["s"], word)
            XCTAssertEqual(try scene.ink("s").count, 0, word)
        }
        for word in ["person", "co2", "h2o", "tcp/ip", "box"] { XCTAssertNil(WrittenWord(word), word) }
    }

    /// "apply T", "turn" and "flip" are what the instructions teach, so on these pictures they show what the picture has to show.
    func testEveryTaughtMovementMovesThem() throws {
        for (word, move) in [("space:[0,-1,0;1,0,0;0,0,1]v(1,1,1)", "apply s"), ("d4", "turn s 90"), ("d4", "flip s 0,0 0,1"), ("(1,2,3)", "apply s"), ("d4/r2", "turn s 90")] {
            let scene = try stamped(word, move: move)
            XCTAssertEqual(scene.reel.movers, ["s"], word)
            let (start, end) = (try scene.ink("s", at: scene.length * 0.3).map(\.bounds), try scene.ink("s").map(\.bounds))
            XCTAssertNotEqual(start, end, "\(word) stands still during \(move)")
        }
    }

    /// The step only says how it comes about. What is there at the end is the picture without a step.
    func testThePlayEndsOnTheStillPicture() throws {
        for word in words {
            for move in ["trace s", "turn s 50"] {
                let scene = try stamped(word, move: move)
                let (end, still) = (try scene.ink("s", at: scene.length), try stamped(word).ink("s"))
                XCTAssertEqual(end.count, still.count, word)
                for (a, b) in zip(end, still) where !a.bounds.isNull { XCTAssertTrue(a.bounds.isClose(to: b.bounds, 1e-3), "\(word) \(move)") }
            }
        }
    }

    /// No name of a picture lies on another one, at rest.
    func testNamesNeverTouch() throws {
        for word in words {
            let names = try stamped(word).ink("s").filter(\.isWords).map { $0.bounds.insetBy(dx: 4, dy: 5) }
            for (index, name) in names.enumerated() {
                for other in names.dropFirst(index + 1) { XCTAssertTrue(name.intersection(other).isEmpty, "\(word): \(name) on \(other)") }
            }
        }
    }

    /// From one frame to the next only a little of the picture changes, and never much more than in the frames around it.
    func testNothingJumpsWhileItMoves() throws {
        for word in ["(1,2)(2,3)", "z12/4", "d4", "d4/s", "s3", "space:u(1,2,1)v(0,1,2)span(u,v)", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)", "space:[0,-1,0;1,0,0;0,0,1]", "space:[1,0,-1;0,1,-1;-1,0,1]"] {
            let scene = try stamped(word, move: "trace s slow")
            let frames = try (0 ... 132).map { try pixels(scene, at: scene.length * Double($0) / 132) }
            let changes = zip(frames, frames.dropFirst()).map(difference)
            let usual = changes.sorted()[changes.count * 9 / 10]
            for (frame, change) in changes.enumerated() { XCTAssertLessThan(change, usual * 2.2 + 0.05, "\(word) jumps at frame \(frame)") }
        }
    }

    /// How much an average pixel changes, of 255.
    private func difference(_ before: [UInt8], _ after: [UInt8]) -> Double {
        var sum = 0
        for index in before.indices { sum += abs(Int(before[index]) - Int(after[index])) }
        return Double(sum) / Double(before.count)
    }

    private func pixels(_ scene: StageScene, at time: Double) throws -> [UInt8] {
        let (width, height) = (Int(scene.size.width) / 2, Int(scene.size.height) / 2)
        var bytes = [UInt8](repeating: 255, count: width * height)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.concatenate(CGAffineTransform(a: 0.5, b: 0, c: 0, d: -0.5, tx: 0, ty: CGFloat(height)))
            try scene.ink("s", at: time).forEach { $0.draw(in: context) }
        }
        return bytes
    }

    /// Two drawings of the same kind side by side do not run into each other.
    func testTwoTablesFitBesideEachOther() throws {
        let scene = try scene("@board sketch \"Two\" -4..4 -2.6..2.6\n@put l stamp d4/s -2,0 5\n@put r stamp s\\d4 2,0 5")
        XCTAssertTrue(box(try scene.ink("l")).intersection(box(try scene.ink("r"))).isEmpty)
    }

    func testTheWordComesBackFromTheShelf() throws {
        for word in ["(1,2,3)(4,5)", "s\\d4", "space:[1,0,0;0,1/2,0;0,0,0]b(1,2,2)"] {
            let stage = try stamped(word, move: "trace s").reel.stage
            let again = try scene(StageText.lines(of: stage).joined(separator: "\n"))
            XCTAssertEqual(again.reel.stage, stage)
            XCTAssertFalse(try again.ink("s").isEmpty)
        }
    }

    func testANameStandsBesideThePicture() throws {
        let scene = try scene("@board sketch \"Named\" -4..4 -2.6..2.6\n@put s stamp (1,2,3) 0,0 4 \"$\\sigma$\"")
        let name = try XCTUnwrap(scene.still.first { $0.id == "@name s" }?.marks.first)
        XCTAssertTrue(box(try scene.ink("s")).insetBy(dx: 3, dy: 3).intersection(name.bounds).isEmpty)
    }
}

extension InkMark {
    /// Words have neither a course nor a path of their own, and a fill has the bounds of its path.
    var isWords: Bool { String(describing: self).contains("words(") }
}
