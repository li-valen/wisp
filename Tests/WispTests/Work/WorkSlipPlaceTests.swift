import CoreGraphics
import XCTest
@testable import Wisp

/// Where the slip hangs, so that it lies on nothing that somebody needs.
final class WorkSlipPlaceTests: XCTestCase {
    private let laptop = Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 874), notch: 38)
    private let away = CGPoint(x: 700, y: 400)

    private func place(
        on displays: [Display]? = nil, pointer: CGPoint? = nil, shown: [CGRect] = [], controls: [CGRect] = [], moved: CGVector? = nil
    ) throws -> CGRect {
        try XCTUnwrap(WorkSlipPlace(displays: displays ?? [laptop], pointer: pointer ?? away, shown: shown, controls: controls, moved: moved).frame)
    }

    func testItHangsInTheMiddleUnderTheMenuBarOfTheDisplayWithThePointer() throws {
        for display in TwoDisplays.all {
            let frame = try place(on: TwoDisplays.all, pointer: CGPoint(x: display.frame.midX, y: display.frame.midY))
            XCTAssertTrue(display.visibleFrame.contains(frame))
            XCTAssertEqual(frame.midX, display.visibleFrame.midX, accuracy: 1)
            XCTAssertLessThan(display.visibleFrame.maxY - frame.maxY, 10)
            XCTAssertEqual(frame.size, WorkSlipView.size)
        }
        XCTAssertNil(WorkSlipPlace(displays: [], pointer: .zero).frame)
    }

    /// With a menu bar that hides itself, all of the display counts as free: the camera would lie on the slip, and the slip on the menu bar when that comes down.
    func testItKeepsBelowTheCameraAndBelowAMenuBarThatHides() throws {
        let hiding = Display(frame: laptop.frame, visibleFrame: laptop.frame, notch: 38)
        XCTAssertLessThanOrEqual(try place(on: [hiding]).maxY, laptop.frame.maxY - 38)
        let monitor = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        XCTAssertLessThanOrEqual(try place(on: [Display(frame: monitor, visibleFrame: monitor)]).maxY, monitor.maxY - 25)
    }

    /// The address field and the tabs of a browser that fills the display.
    func testItGoesAlongTheEdgeToWhereItCoversLeast() throws {
        let field = CGRect(x: 480, y: 905, width: 560, height: 30), tools = CGRect(x: 1300, y: 905, width: 200, height: 30), back = CGRect(x: 90, y: 905, width: 60, height: 30)
        let frame = try place(controls: [field, tools, back])
        for control in [field, tools, back] { XCTAssertLessThan(frame.intersection(control).area, 0.1 * control.area + 1, "\(frame) on \(control)") }
        XCTAssertEqual(frame.maxY, try place().maxY, "always at the edge")
        let small = CGRect(x: 740, y: 905, width: 10, height: 10)
        XCTAssertEqual(try place(controls: [small]), try place(), "that is not worth the way")
    }

    func testItIsNotWhereThePointerIsNorOnWhatWispShows() throws {
        let usual = try place(), pointer = CGPoint(x: usual.midX, y: usual.midY)
        XCTAssertFalse(try place(pointer: pointer).contains(pointer))
        let board = CGRect(x: usual.minX - 40, y: 300, width: 500, height: 640)
        XCTAssertFalse(try place(shown: [board]).intersects(board))
    }

    func testItStaysOnTheDisplayWhateverIsInTheWay() throws {
        for display in [laptop] + TwoDisplays.all {
            for x in stride(from: display.frame.minX + 1, to: display.frame.maxX, by: 53) {
                let frame = try place(on: [display], pointer: CGPoint(x: x, y: display.visibleFrame.maxY - 20), shown: [display.frame])
                XCTAssertTrue(display.visibleFrame.contains(frame), "\(x): \(frame)")
            }
        }
    }

    func testWhereTheyHaveDraggedItItComesAgainOnAnyDisplay() throws {
        let usual = try place(), moved = CGVector(dx: 400, dy: -30)
        XCTAssertEqual(try place(controls: [usual], moved: moved), usual.offsetBy(dx: 400, dy: -30))
        for display in TwoDisplays.all {
            let frame = try place(on: [display], moved: CGVector(dx: 5000, dy: -5000))
            XCTAssertTrue(display.visibleFrame.contains(frame))
        }
    }
}
