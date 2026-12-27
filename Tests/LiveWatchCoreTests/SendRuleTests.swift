@testable import LiveWatchCore
import XCTest

final class SendRuleTests: XCTestCase {
    /// A 14-inch MacBook Pro.
    private let picture = PixelRect(x: 0, y: 0, width: 1596, height: 1036)

    private func need(
        _ areas: [PixelRect], in picture: PixelRect? = nil, partsSinceWhole: Int = 0, hasNumber: Bool = true
    ) -> PictureNeed {
        SendRule.need(
            new: areas, in: picture ?? self.picture, partsSinceWhole: partsSinceWhole, hasNumber: hasNumber
        )
    }

    func testNothingNewNeedsNoPicture() {
        XCTAssertEqual(need([]), .nothing)
        XCTAssertEqual(need([], partsSinceWhole: 4, hasNumber: false), .nothing, "not even when a whole one is due")
    }

    func testAPartIsTheBoxAroundEverythingNewWithAMargin() {
        let areas = [PixelRect(x: 500, y: 300, width: 200, height: 100), PixelRect(x: 800, y: 500, width: 10, height: 12)]
        XCTAssertEqual(need(areas), .part(PixelRect(x: 460, y: 260, width: 390, height: 292)))
    }

    func testASmallChangeGetsTheSmallestPartAroundIt() {
        let letter = PixelRect(x: 700, y: 400, width: 8, height: 10)
        XCTAssertEqual(need([letter]), .part(PixelRect(x: 564, y: 307, width: 280, height: 196)))
    }

    func testAPartInACornerIsMovedInsideAndKeepsItsSize() {
        XCTAssertEqual(
            need([PixelRect(x: 0, y: 0, width: 5, height: 5)]), .part(PixelRect(x: 0, y: 0, width: 280, height: 196))
        )
        XCTAssertEqual(
            need([PixelRect(x: 1590, y: 1030, width: 6, height: 6)]),
            .part(PixelRect(x: 1316, y: 840, width: 280, height: 196))
        )
    }

    func testTheMarginIsCutAtTheEdge() {
        XCTAssertEqual(
            need([PixelRect(x: 10, y: 700, width: 400, height: 336)]),
            .part(PixelRect(x: 0, y: 660, width: 450, height: 376))
        )
    }

    func testMoreThanFortyPercentIsSentWhole() {
        let square = PixelRect(x: 0, y: 0, width: 1000, height: 1000)
        XCTAssertEqual(
            need([PixelRect(x: 0, y: 0, width: 1000, height: 400)], in: square),
            .part(PixelRect(x: 0, y: 0, width: 1000, height: 440)), "forty percent is not more than forty"
        )
        XCTAssertEqual(need([PixelRect(x: 0, y: 0, width: 1000, height: 401)], in: square), .whole)
    }

    func testSmallChangesFarApartAreSentWhole() {
        let corners = [PixelRect(x: 1500, y: 4, width: 60, height: 14), PixelRect(x: 80, y: 950, width: 40, height: 14)]
        XCTAssertEqual(need(corners), .whole, "the box around them is nearly the whole picture")
    }

    func testAPartThatIsEverythingIsAWholePicture() {
        let small = PixelRect(x: 0, y: 0, width: 280, height: 150)
        XCTAssertEqual(need([PixelRect(x: 100, y: 70, width: 5, height: 5)], in: small), .whole)
    }

    func testOnAPictureSmallerThanTheSmallestPartItIsCut() {
        let narrow = PixelRect(x: 0, y: 0, width: 200, height: 900)
        XCTAssertEqual(
            need([PixelRect(x: 100, y: 400, width: 10, height: 10)], in: narrow),
            .part(PixelRect(x: 0, y: 307, width: 200, height: 196))
        )
    }

    func testAfterFourPartsAndWithoutANumberItIsWhole() {
        let letter = [PixelRect(x: 700, y: 400, width: 8, height: 10)]
        XCTAssertNotEqual(need(letter, partsSinceWhole: 3), .whole)
        XCTAssertEqual(need(letter, partsSinceWhole: 4), .whole)
        XCTAssertEqual(need(letter, hasNumber: false), .whole)
    }

    /// Whatever changes: all of it is in the part, and the part is in the picture.
    func testAPartAlwaysHoldsEverythingNew() {
        var random = SendGateScene.Numbers(seed: 7)
        for _ in 0..<2_000 {
            let areas = (0..<Int.random(in: 1...4, using: &random)).map { _ in
                let (x, y) = (Int.random(in: 0..<1596, using: &random), Int.random(in: 0..<1036, using: &random))
                return PixelRect(
                    x: x, y: y, width: Int.random(in: 1...min(400, 1596 - x), using: &random),
                    height: Int.random(in: 1...min(300, 1036 - y), using: &random)
                )
            }
            guard case let .part(part) = need(areas) else { continue }
            XCTAssertTrue(areas.allSatisfy(part.contains))
            XCTAssertTrue(picture.contains(part))
            XCTAssertGreaterThanOrEqual(part.width, 280)
            XCTAssertGreaterThanOrEqual(part.height, 196)
        }
    }
}
