import LiveWatchCore
import XCTest
@testable import ReflexCore

/// A target with rings is made of pieces, and stands on a page that has more on it.
final class LookPiecesTests: XCTestCase {
    private let area = PixelRect(x: 0, y: 0, width: 1000, height: 700), blue = PixelColor(red: 43, green: 135, blue: 209)
    private let pale = PixelColor(red: 148, green: 194, blue: 232), paper = PixelColor(red: 230, green: 232, blue: 244)

    /// Eight thin bars with a little of the ground between them.
    private func target(_ x: Int, _ y: Int) -> [Shape] {
        (0..<8).map { Shape(box: PixelRect(x: x - 43 + $0 * 11, y: y - 44, width: 8, height: 88), color: pale) }
    }

    private func page(_ more: [Shape], edge: Bool) -> ColorPicture {
        let bars = [Shape(box: PixelRect(x: 0, y: 0, width: 1000, height: 44), color: .white), Shape(box: PixelRect(x: 0, y: 520, width: 1000, height: 180), color: paper)]
        return Painter.picture(bars + (edge ? [Shape(box: PixelRect(x: 0, y: 0, width: 2, height: 700), color: .black)] : []) + more, on: blue, area, at: 0, serial: 0)
    }

    private func look() throws -> Look { try XCTUnwrap(LookFinder.sample(page(target(500, 250), edge: false), 505, 250, in: area)) }

    func testALineAlongTheEdgeOfTheWindowSwallowsNothing() throws {
        let look = try look()
        XCTAssertTrue(look.isFigure)
        for place in [(500, 250), (300, 400), (90, 120), (940, 460)] {
            let found = LookFinder.things(page(target(place.0, place.1), edge: true), look, in: area)
            XCTAssertEqual(found.count, 1, "\(place)")
            XCTAssertTrue(found.first.map { abs($0.midX - place.0) <= 4 && abs($0.midY - place.1) <= 4 } ?? false, "\(place) \(found)")
        }
    }

    /// The box around a line of text that runs down the page is much larger than the text.
    func testWhatIsScatteredAroundATargetDoesNotSwallowItEither() throws {
        let steps = (0..<40).map { Shape(box: PixelRect(x: 60 + $0 * 12, y: 60 + $0 * 11, width: 10, height: 9), color: .white) }
        let found = LookFinder.things(page(steps + target(420, 180), edge: false), try look(), in: area)
        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found.first.map { abs($0.midX - 420) <= 4 && abs($0.midY - 180) <= 4 } ?? false, "\(found)")
    }

    func testATargetIsAlsoFoundWithMuchTextOnThePage() throws {
        let text = (0..<1_500).map { Shape(box: PixelRect(x: 20 + $0 % 100 * 9, y: 540 + $0 / 100 * 10, width: 3, height: 5), color: .black) }
        XCTAssertEqual(LookFinder.things(page(text + target(300, 300), edge: false), try look(), in: area).count, 1)
    }
}
