import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

final class TwoPlotsTests: XCTestCase {
    private let answer = """
    @board plot "Two" 0..10 0..60 0..11 play
    @put b 7 "seconds"
    @put s 5x-5sin(x) 0..b "way"
    @put P b,5b-5sin(b)
    @put v 5-5cos(x) "speed" below
    @put Q b,v(b) below
    @put T 3,4 "low" below
    @move run b 0
    """

    func testBothPlotsShareXAndKeepToTheirHalf() throws {
        let scene = try stageScene(answer)
        let lower = try XCTUnwrap(scene.lower)
        XCTAssertEqual(scene.room.x, lower.room.x)
        XCTAssertEqual(scene.room.point(Spot(3, 0)).x, lower.room.point(Spot(3, 0)).x)
        XCTAssertGreaterThan(lower.room.area.minY, scene.room.area.maxY + 10)
        XCTAssertEqual(lower.room.y.upperBound, 11, accuracy: 1e-9)
        for (id, room) in [("s", scene.room), ("P", scene.room), ("v", lower.room), ("Q", lower.room), ("@name T", lower.room), ("@name s", scene.room)] {
            let ink = scene.ink(id).map(\.bounds)
            XCTAssertFalse(ink.isEmpty, id)
            XCTAssertTrue(ink.allSatisfy { room.reach.insetBy(dx: -12, dy: -12).contains($0) }, id)
        }
    }

    func testWhatSlidesStandsOnOneLineAtEveryMoment() throws {
        let scene = try stageScene(answer)
        for part in [0.1, 0.4, 0.7, 1] {
            let frame = scene.reel.frame(at: scene.length * part)
            let places = try ["P", "Q"].map { try XCTUnwrap(scene.inked(try XCTUnwrap(frame.figure($0))).last).bounds.midX }
            XCTAssertEqual(places[0], places[1], accuracy: 1e-9)
        }
    }

    func testTheLinesOfTheStageMakeTheSameStage() throws {
        let stage = try stageScene(answer).reel.stage
        let lines = StageText.lines(of: stage)
        XCTAssertTrue(lines[0].hasSuffix("0..10 0..60 0..11 play"))
        XCTAssertEqual(try stageScene(lines.joined(separator: "\n")).reel.stage.things, stage.things)
    }

    func testWithoutAThirdRangeEverythingIsOnOnePlot() throws {
        let scene = try stageScene("@board plot \"One\" 0..1 0..1\n@put f x below")
        XCTAssertNil(scene.lower)
        XCTAssertFalse(scene.ink("f").isEmpty)
    }

    func testAnAreaIsReadInTheNumbersOfItsPlot() throws {
        let scene = try stageScene(answer)
        let lower = try XCTUnwrap(scene.lower).room
        let words = scene.words(forArea: CGRect(origin: lower.point(Spot(2, 8)), size: CGSize(width: lower.scale.width * 2, height: lower.scale.height * 4)))
        XCTAssertEqual(words, "x from 2 to 4, y from 4 to 8")
    }
}
