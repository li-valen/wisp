import CoreGraphics
import Metal
import XCTest
@testable import WispModels

final class TurningTests: XCTestCase {
    private let rest = Viewpoint(yaw: 20, pitch: 15)

    func testItTurnsByItselfOnceAndThenStands() {
        let turning = Turning(rest, at: 10, isStill: false)
        XCTAssertEqual(turning.view(at: 10).yaw, rest.yaw - Turning.swing, accuracy: 0.001)
        XCTAssertTrue(turning.isMoving(at: 10.5))
        XCTAssertEqual(turning.view(at: 10 + Turning.arrival), rest)
        XCTAssertFalse(turning.isMoving(at: 10 + Turning.arrival))
    }

    func testWithReduceMotionNothingTurnsByItself() {
        let turning = Turning(rest, at: 10, isStill: true)
        XCTAssertEqual(turning.view(at: 10), rest)
        XCTAssertFalse(turning.isMoving(at: 10))
        XCTAssertEqual(turning.returned(at: 11).view(at: 11), rest)
        XCTAssertEqual(turning.posed(ModelPose(apart: 1), at: 11).pose(at: 11).apart, 1)
    }

    func testItGoesWithTheHandAndStaysThere() {
        let held = Turning(rest, at: 0, isStill: true).grabbed(at: CGPoint(x: 100, y: 100), 1), dragged = held.dragged(to: CGPoint(x: 60, y: 120)).letGo()
        XCTAssertGreaterThan(dragged.view(at: 2).yaw, rest.yaw)
        XCTAssertGreaterThan(dragged.view(at: 2).pitch, rest.pitch)
        XCTAssertEqual(dragged.view(at: 99), dragged.view(at: 2))
        XCTAssertLessThanOrEqual(held.dragged(to: CGPoint(x: 0, y: 9000)).view(at: 2).pitch, 80, "not over the top")
    }

    func testAHandMayTakeHoldOfItInTheMiddle() {
        let turning = Turning(rest, at: 0, isStill: false), half = turning.view(at: 0.3)
        XCTAssertEqual(turning.grabbed(at: .zero, 0.3).view(at: 5), half)
    }

    func testItComesBackTheShortWay() {
        let away = Turning(rest, at: 0, isStill: false).grabbed(at: .zero, 5).dragged(to: CGPoint(x: -700, y: 0)).letGo()
        let back = away.returned(at: 6)
        XCTAssertLessThanOrEqual(abs(back.view(at: 6).yaw - rest.yaw), 180)
        XCTAssertEqual(back.view(at: 6 + Turning.wayBack), rest)
    }

    @MainActor
    func testAClickLightsAPartAndADragTurnsIt() throws {
        var time = 0.0, told: [String] = []
        let desk = ModelDesk(Pair.model, reducesMotion: true) { time }
        desk.size = CGSize(width: 620, height: 460)
        desk.onPart = { told += [$0.id] }
        let spot = CGPoint(x: 310, y: 230)
        desk.press(at: spot)
        desk.release()
        XCTAssertEqual(desk.lit?.name, "ball")
        time = 1
        let place = desk.lit?.spot
        desk.press(at: spot)
        desk.drag(to: CGPoint(x: spot.x + 80, y: spot.y))
        XCTAssertNotEqual(desk.lit?.spot, place, "the line goes along")
        desk.release()
        XCTAssertEqual(told, ["ball"])
        XCTAssertNotEqual(desk.view, desk.model.view)
        desk.press(at: spot)
        desk.release(clicks: 2)
        time = 2
        XCTAssertEqual(desk.view, desk.model.view)
        desk.press(at: CGPoint(x: 2, y: 2))
        desk.release()
        XCTAssertNil(desk.lit)
    }

    @MainActor
    func testANameMovesOnlyWhenTheModelHasTurnedUnderIt() throws {
        let desk = ModelDesk(Pair.model, reducesMotion: true) { 0 }
        desk.size = CGSize(width: 620, height: 460)
        desk.light(desk.model.parts[1])
        let name = try XCTUnwrap(desk.lit)
        desk.settle()
        XCTAssertEqual(desk.lit, name)
        desk.press(at: .zero)
        desk.drag(to: CGPoint(x: 360, y: 0))
        desk.release()
        let later = try XCTUnwrap(desk.lit), box = ModelName.frame(of: later.name, at: later.place)
        XCTAssertNil(desk.model.part(at: CGPoint(x: box.midX, y: box.midY), from: desk.view, size: desk.size))
    }

    @MainActor
    func testTheViewDrawsWithoutAWindow() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("no Metal here") }
        let desk = ModelDesk(Pair.model, reducesMotion: true), view = ModelCanvas(desk, try ModelRenderer())
        XCTAssertFalse(view.frame(), "it has no size yet")
        view.setFrameSize(CGSize(width: 300, height: 200))
        view.layout()
        XCTAssertTrue(view.frame())
    }
}
