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

    /// Between two frames every mark is where it was, or nearly. New ones come in so faintly that nobody sees them come.
    func testNothingJumpsWhileItMoves() throws {
        for word in ["(1,2)(2,3)", "z12/4", "d4", "d4/s", "s3", "space:u(1,2,1)v(0,1,2)span(u,v)", "space:[1,0,0;0,1,0;0,0,0]b(1,2,2)", "space:[0,-1,0;1,0,0;0,0,1]"] {
            let scene = try stamped(word, move: "trace s slow")
            let frames = try (1 ... 240).map { try scene.ink("s", at: scene.length * Double($0) / 240) }
            for (before, after) in zip(frames, frames.dropFirst()) where before.count == after.count {
                for (a, b) in zip(before, after) where !a.bounds.isNull && !b.bounds.isNull && a.opacity > 0.1 {
                    XCTAssertTrue(a.bounds.isClose(to: b.bounds, 16), "\(word): \(a.bounds) then \(b.bounds)")
                }
            }
        }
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
