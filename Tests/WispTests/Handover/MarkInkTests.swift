import WispCanvas
import XCTest
@testable import Wisp

@MainActor
final class MarkInkTests: XCTestCase {
    private func screen(_ marks: [DrawCommand]) -> DrawnScreen {
        DrawnScreen(id: 1, displayFrame: TwoDisplays.monitor.frame, picture: TwoDisplays.monitorPicture, marks: marks)
    }

    func testItFindsTheRingAndItsLabelAndNothingElse() throws {
        let ring = screen([.circle(around: CGRect(x: 800, y: 450, width: 100, height: 30), label: "Export")])
        let ink = try XCTUnwrap(MarkInk(on: ring))
        let area = try XCTUnwrap(ring.markedAreas.first).insetBy(dx: 36, dy: 36)
        XCTAssertEqual(ink.covered(in: area.insetBy(dx: 40, dy: 15)), 0, "The ring is empty inside")
        XCTAssertGreaterThan(ink.covered(in: area.insetBy(dx: -20, dy: -20)), 500)
        let below = CGRect(x: area.minX, y: area.minY - 55, width: area.width, height: 34)
        XCTAssertGreaterThan(ink.covered(in: below), 600, "The label")
        XCTAssertEqual(ink.covered(in: CGRect(x: area.minX, y: area.maxY + 100, width: 300, height: 200)), 0)
        XCTAssertEqual(ink.covered(in: TwoDisplays.laptop.frame), 0, "Another display")
        XCTAssertNil(MarkInk(on: screen([])))
    }

    func testItIsQuick() throws {
        let marks: [DrawCommand] = (1...6).map { .step(number: $0, at: CGPoint(x: 200 * $0, y: 100 * $0), label: "Step number \($0)") }
        _ = MarkInk(on: screen(marks))
        let time = try ContinuousClock().measure { _ = try XCTUnwrap(MarkInk(on: screen(marks))) }
        print("MarkInk took \(time)")
        XCTAssertLessThan(time, .milliseconds(250))
    }
}
