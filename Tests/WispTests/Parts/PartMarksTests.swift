import CoreGraphics
import LiveWatchCore
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

final class PartMarksTests: XCTestCase {
    private let parts = [3: PartOrigin(screen: 1, x: 100, y: 40)]

    func testWhatIsMarkedOnAPartGoesOnItsScreen() {
        let (at, area) = (CGPoint(x: 5, y: 6), CGRect(x: 5, y: 6, width: 30, height: 20))
        let (there, areaThere) = (CGPoint(x: 105, y: 46), CGRect(x: 105, y: 46, width: 30, height: 20))
        for (mark, moved) in [
            (DrawCommand.point(at: at, label: "a", screen: 3), DrawCommand.point(at: there, label: "a", screen: 1)),
            (.circle(around: area, label: "a", screen: 3), .circle(around: areaThere, label: "a", screen: 1)),
            (.box(around: area, label: "a", screen: 3), .box(around: areaThere, label: "a", screen: 1)),
            (.arrow(from: at, to: .zero, label: "a", screen: 3), .arrow(from: there, to: CGPoint(x: 100, y: 40), label: "a", screen: 1)),
            (.underline(at: at, width: 9, label: "a", screen: 3), .underline(at: there, width: 9, label: "a", screen: 1)),
            (.step(number: 2, at: at, label: "a", screen: 3), .step(number: 2, at: there, label: "a", screen: 1)),
            (.pen(through: [at, .zero], label: "a", screen: 3), .pen(through: [there, CGPoint(x: 100, y: 40)], label: "a", screen: 1)),
            (.marker(over: area, label: "a", screen: 3), .marker(over: areaThere, label: "a", screen: 1)),
        ] { XCTAssertEqual(mark.onWholeScreen(parts), moved) }
    }

    func testEverythingElseStaysAsItIs() {
        for mark in [DrawCommand.point(at: .zero, screen: 1), .box(around: .zero, screen: 2), .item(text: "a"), .clear] {
            XCTAssertEqual(mark.onWholeScreen(parts), mark)
        }
    }

    /// Through `Drawings`, from the line that Claude writes to the mark on the screen.
    @MainActor
    func testALineAboutAPartDrawsOnTheWholeScreen() throws {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 500)
        let drawings = Drawings(displays: { [Display(frame: frame, visibleFrame: frame)] }, pointer: { .zero })
        let image = ScreenImage(jpeg: Data(), label: "The only screen", size: PixelSize(width: 800, height: 500))
        _ = drawings.begin(
            question: "Where?", on: [CapturedScreen(image: image, displayFrame: frame, hasCursor: true)], isDrawing: true
        )
        drawings.parts = { [parts] in parts }
        _ = drawings.words(in: "@box 10 10 50 20 \"Here\" s3\n")
        XCTAssertEqual(
            drawings.screens.first?.marks, [.box(around: CGRect(x: 110, y: 50, width: 50, height: 20), label: "Here", screen: 1)]
        )
    }
}
