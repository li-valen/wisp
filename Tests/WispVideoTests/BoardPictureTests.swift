import CoreGraphics
import ImageIO
import WispCanvas
import WispVisuals
import XCTest
@testable import WispVideo

final class BoardPictureTests: XCTestCase {
    private func boards() throws -> [(String, LaidOutVisual)] {
        let math = "@board math \"Rank and nullity\"\n@math \"\\dim V = \\dim \\ker T + \\dim \\operatorname{im} T\"\n"
        return [
            ("a stage", .stage(try scene(Answer.slide))), ("a plane", try plane()),
            ("lines", .sheet(SheetLayout.layout(visual(math).sheet, in: CGSize(width: 700, height: 500)).settled())),
        ]
    }

    func testEveryKindOfBoardBecomesAPicture() throws {
        for (name, board) in try boards() {
            let data = try BoardPicture(board, title: name).data(as: .png)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil), name)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), name)
            XCTAssertEqual(CGFloat(image.width), (board.size.width * 3).rounded(), name)
            let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertEqual(about?[kCGImagePropertyDPIWidth] as? Double ?? 0, 216, accuracy: 0.5, name)
            XCTAssertEqual(image.pixels(in: CGRect(x: 0, y: 0, width: 1, height: 1))[3], 0, "the corner of \(name) is clear")
            XCTAssertLessThanOrEqual(difference(image.color(300, 12), [0xFF, 0xF4, 0xE8]), 4, name)
            XCTAssertTrue(image.hasInk, name)
        }
    }

    func testAPageIsAsLargeAsTheSheetAndHoldsText() throws {
        for (name, board) in try boards() {
            let data = try BoardPicture(board, title: name).data(as: .pdf)
            let file = try XCTUnwrap(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init), name)
            XCTAssertEqual(file.numberOfPages, 1)
            XCTAssertEqual(try XCTUnwrap(file.page(at: 1)).getBoxRect(.mediaBox).size, board.size, name)
            // Outlines take far less than the pixels of the sheet.
            XCTAssertLessThan(data.count, 200_000, name)
        }
    }

    func testAMomentOfAPlayIsWhatIsSeenThen() throws {
        for (name, board) in try boards().prefix(2) {
            let start = try BoardPicture(board, title: name, at: 0).image(scale: 1)
            let end = try BoardPicture(board, title: name).image(scale: 1)
            XCTAssertNotEqual(start.pixels(), end.pixels(), name)
            XCTAssertEqual(start.width, end.width)
        }
    }

    func testAMomentOfAStillBoardIsTheBoard() throws {
        let board = try XCTUnwrap(try boards().last).1
        XCTAssertEqual(try BoardPicture(board, title: "", at: 0).image(scale: 1).pixels(), try BoardPicture(board, title: "").image(scale: 1).pixels())
    }

    func testItIsSavedUnderItsTitle() throws {
        let folder = Folder()
        let picture = BoardPicture(.stage(try scene(Answer.slide)), title: "Dot")
        try picture.save(as: .png, in: folder.saving)
        try picture.save(as: .pdf, in: folder.saving)
        XCTAssertEqual(try folder.files(), ["Dot.pdf", "Dot.png"])
    }

    func testAnEmptySizeIsNoPicture() throws {
        XCTAssertThrowsError(try BoardPicture(.stage(try scene(Answer.slide)), title: "").image(scale: 0))
    }
}

private extension CGImage {
    var hasInk: Bool {
        let pixels = pixels()
        return stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] < 120 && pixels[$0 + 3] == 255 }.count > 200
    }
}
