import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// "Look up when the library closes, and tell me", and they go on writing. The board with the answer keeps off their words, whatever was opened behind them.
@MainActor
final class BoardAfterPageTests: XCTestCase {
    private static let board = "@board flow \"Library today\"\n@node a \"Open until nine\" start\n@node b \"Closed on Mondays\"\n@edge a b\nIt is open until nine.\n"

    /// Something to read everywhere but in the lower part of the screen.
    private func essay() throws -> ScreenTexture {
        let size = TwoDisplays.laptop.frame.size
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(gray: 0, alpha: 1)
        for y in stride(from: 700, to: 940, by: 12) { for x in stride(from: 40, to: 1480, by: 8) { context.fill(CGRect(x: x, y: y, width: 4, height: 6)) } }
        return try XCTUnwrap(ScreenTexture(try XCTUnwrap(context.makeImage()), size: size))
    }

    private func place(after steps: (Drawings) -> Void) throws -> CGRect {
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 300, y: 900) }), texture = try essay()
        _ = drawings.begin(question: "Look up when the library closes", on: Array(TwoDisplays.pictures().prefix(1)), isDrawing: true)
        drawings.looked(at: [DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame)])
        drawings.screens = drawings.screens.map { $0.with(texture: texture) }
        steps(drawings)
        _ = drawings.words(in: Self.board) + drawings.finish()
        return try XCTUnwrap(drawings.boards.first).frame
    }

    func testABoardKeepsOffTheirWordsAlsoAfterAPageWasOpened() throws {
        let app = try place { $0.screenChanges(.none, isCovered: true) }
        // A page can go into the window in front. Then it turns out that it lies behind that.
        let page = try place {
            $0.screenChanges(.none)
            $0.screenChanges(.none, isCovered: true)
        }
        XCTAssertLessThan(app.maxY, 700, "where nothing is to be read")
        XCTAssertEqual(page, app)
    }

    /// Nobody knows yet what is there now, so nothing is marked.
    func testNothingIsMarkedUntilThereAreNewPictures() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var pointed = 0
        _ = drawings.begin(question: "Look it up", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.onPoint = { _ in pointed += 1 }
        _ = drawings.words(in: "@circle 100 100 80 40 \"Share\"\nHere.\n")
        drawings.screenChanges(.none)
        _ = drawings.words(in: "@circle 100 100 80 40 \"Share\"\n@point 300 300 \"There\"\n@bracket 400 300 300 200 \"These\"\nHere.\n")
        XCTAssertFalse(drawings.screens.hasMarks)
        XCTAssertEqual(pointed, 0)
        drawings.lookAnew(at: TwoDisplays.pictures())
        _ = drawings.words(in: "@circle 100 100 80 40 \"Share\"\nHere.\n") + drawings.finish()
        XCTAssertTrue(drawings.screens.hasMarks)
    }
}
