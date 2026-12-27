import AppKit
import SwiftUI
import XCTest
@testable import WispCanvas

final class PictureTests: XCTestCase {
    private func element(_ rect: CGRect) -> InkElement {
        InkElement(key: .node("a"), frame: rect, parts: [.fill(CGPath(rect: rect, transform: nil), InkColor(0xFF0000))])
    }

    func testAPictureCoversOnlyTheInkAndSitsOnWholePixels() throws {
        let picture = try XCTUnwrap(InkPicture(of: [element(CGRect(x: 10.3, y: 80, width: 20, height: 10))], in: CGSize(width: 200, height: 100), displayScale: 2))
        XCTAssertTrue(picture.frame.contains(CGRect(x: 10.3, y: 80, width: 20, height: 10)))
        XCTAssertLessThan(picture.frame.width, 30)
        for side in [picture.frame.minX, picture.frame.minY, picture.frame.width, picture.frame.height] { XCTAssertEqual(side * 2, (side * 2).rounded()) }
        XCTAssertEqual(CGFloat(picture.image.width), picture.frame.width * 2)
        XCTAssertNil(InkPicture(of: [], in: CGSize(width: 200, height: 100), displayScale: 2))
        XCTAssertNil(InkPicture(of: [element(CGRect(x: 900, y: 0, width: 5, height: 5))], in: CGSize(width: 200, height: 100), displayScale: 2))
        XCTAssertNotNil(InkPicture(of: [element(CGRect(x: 0, y: 0, width: 5, height: 5))], in: CGSize(width: 200, height: 100), displayScale: .nan))
    }

    /// Runs the live view without a window until it has come to rest, and compares it with the still one.
    @MainActor
    func testALiveBoardComesToRestAsTheStillPicture() async throws {
        let board = Board(.flow, "a>ok? ok?>b:yes ok?>c:no", title: "Live").applying(.focus(id: "ok?"))
        let laidOut = BoardLayout.layout(board, in: CGSize(width: 700, height: 400)).settled()
        let live = NSHostingView(rootView: BoardView(laidOut: laidOut))
        let still = NSHostingView(rootView: BoardView(laidOut: laidOut, progress: 1))
        for view in [live, still] {
            view.frame = CGRect(origin: .zero, size: laidOut.size)
            view.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .seconds(1.2))
        let (first, second) = (try pixels(of: live), try pixels(of: still))
        XCTAssertEqual(first.count, second.count)
        XCTAssertGreaterThan(Set(second).count, 50, "something is drawn")
        let differing = zip(first, second).filter { abs(Int($0) - Int($1)) > 2 }.count
        XCTAssertLessThan(Double(differing) / Double(second.count), 0.001)
    }

    @MainActor
    private func pixels(of view: NSView) throws -> [UInt8] {
        view.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        let data = try XCTUnwrap(picture.bitmapData)
        return Array(UnsafeBufferPointer(start: data, count: picture.bytesPerRow * picture.pixelsHigh))
    }
}
