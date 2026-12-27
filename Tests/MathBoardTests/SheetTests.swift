import AppKit
import SwiftUI
import XCTest
@testable import WispCanvas

/// All kinds of board behind one door, still and live.
@MainActor
final class SheetTests: XCTestCase {
    private let size = CGSize(width: 640, height: 420)
    private static let lines = "@board math \"Live\"\n@math \"T^2 = \\frac{1}{2} T\" \"given\"\n@math \"\\lambda^2 = \\tfrac12 \\lambda\" \"on $v$\""
    private static let diagram = DiagramFixture.triangle.stream
    private static let flow = "@board flow \"Is $T$ onto?\"\n@node a \"$\\im T = W$\" start\n@node b \"Yes\" result\n@edge a b \"so $w = Tv$\""

    private func sheet(_ stream: String) -> LaidOutSheet { SheetLayout.layout(live(stream), in: size) }

    // MARK: Which board

    func testABoardIsLaidOutAsWhatItSaysOrElseAsWhatItHolds() {
        func kind(_ stream: String) -> String {
            switch sheet(stream) {
            case .ink: "ink"
            case .lines: "lines"
            case .diagram: "diagram"
            case .plane: "plane"
            case .text: "text"
            }
        }
        XCTAssertEqual([Self.lines, Self.diagram, Self.flow].map(kind), ["lines", "diagram", "ink"])
        XCTAssertEqual(kind("@math \"x\""), "lines", "the @board line was forgotten")
        XCTAssertEqual(kind("@board math \"t\"\n@obj a 1 1 \"A\""), "diagram")
        XCTAssertEqual(kind("@board diagram \"t\"\n@node a \"A\""), "ink")
        XCTAssertEqual(kind("@board diagram \"t\""), "ink", "the engine draws a title that stands alone")
        XCTAssertEqual(kind(Self.lines + "\n@board flow \"Next\"\n@node a \"A\""), "ink")
        guard case let .lines(board) = sheet("@board flow \"Mixed up\"\n@math \"x\"") else { return XCTFail("no lines") }
        XCTAssertEqual(board.board.title, "Mixed up")
    }

    func testTheSheetHugsItsBoardAndNeverOutgrowsItsRoom() {
        for stream in [Self.lines, Self.diagram] {
            let whole = sheet(stream)
            XCTAssertEqual(whole.size, size)
            for cut in [whole.growing(), whole.settled()] {
                XCTAssertLessThan(cut.size.height, size.height)
                XCTAssertLessThan(cut.size.width, size.width)
            }
            XCTAssertEqual(whole.settled(), whole.growing().settled(), "settling starts from the room, not from the sheet")
        }
    }

    func testABoardThatIsTooSmallToReadGetsMoreRoom() {
        let stream = "@board math \"Many\"\n" + (1 ... 16).map { "@math \"x_{\($0)} = \($0)\"" }.joined(separator: "\n")
        let room = CGSize(width: 1000, height: 900)
        guard case let .lines(small) = sheet(stream), case let .lines(large) = SheetLayout.layout(live(stream), preferring: size, upTo: room) else {
            return XCTFail("no lines")
        }
        XCTAssertGreaterThan(large.em, small.em)
        XCTAssertEqual(SheetLayout.layout(live(Self.lines), preferring: size, upTo: room).size, size, "others stay as they are")
    }

    // MARK: Views

    func testEveryBoardDrawsOffScreenInBothSchemes() throws {
        for stream in [Self.lines, Self.diagram, Self.flow, "@board math \"Only a title\"", ""] {
            for scheme in [ColorScheme.light, .dark] {
                let laidOut = sheet(stream).settled()
                let image = try XCTUnwrap(ImageRenderer(content: SheetView(laidOut: laidOut, progress: 1).environment(\.colorScheme, scheme)).cgImage)
                XCTAssertEqual(CGFloat(image.width), laidOut.size.width)
            }
        }
    }

    /// The clock has to stop at the finished board, and nothing may be lost on the way there.
    func testABoardThatStreamsInEndsUpLikeItsStill() throws {
        for stream in [Self.lines, Self.diagram] {
            let moments = stream.components(separatedBy: "\n").indices.map { sheet(stream.components(separatedBy: "\n")[...$0].joined(separator: "\n")).growing() }
            let feed = Feed(moments[1])
            let window = hiddenWindow(Live(feed: feed))
            for next in moments.dropFirst(2) {
                feed.sheet = next
                spin(0.03)
            }
            feed.sheet = try XCTUnwrap(moments.last).settled()
            spin(0.05)
            let moving = try XCTUnwrap(picture(of: window))
            spin(0.9)
            let live = try XCTUnwrap(picture(of: window))
            let still = hiddenWindow(SheetView(laidOut: feed.sheet, progress: 1).environment(\.colorScheme, .light))
            XCTAssertLessThan(difference(live, try XCTUnwrap(picture(of: still))), 0.004)
            XCTAssertGreaterThan(difference(moving, live), 0.002, "it glides to its final size")
        }
    }

    func testVoiceOverNeverHearsLaTeX() {
        for stream in [Self.lines, Self.diagram, Self.flow] {
            let summary = sheet(stream).spokenSummary
            XCTAssertFalse(summary.isEmpty)
            XCTAssertFalse(summary.contains("$") || summary.contains("\\"), summary)
        }
    }

    // MARK: Helpers

    private final class Feed: ObservableObject {
        @Published var sheet: LaidOutSheet
        init(_ sheet: LaidOutSheet) { self.sheet = sheet }
    }

    private struct Live: View {
        @ObservedObject var feed: Feed
        var body: some View { SheetView(laidOut: feed.sheet).environment(\.colorScheme, .light) }
    }

    /// A window that is never put on the screen.
    private func hiddenWindow(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func picture(of window: NSWindow) -> NSBitmapImageRep? {
        guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    /// The share of sampled pixels that differ clearly.
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        let points = stride(from: 0, to: a.pixelsWide, by: 3).flatMap { x in stride(from: 0, to: a.pixelsHigh, by: 3).map { (x, $0) } }
        let changed = points.filter { x, y in
            guard let one = a.colorAt(x: x, y: y), let two = b.colorAt(x: x, y: y) else { return true }
            let gaps = [one.redComponent - two.redComponent, one.greenComponent - two.greenComponent, one.blueComponent - two.blueComponent]
            return gaps.contains { abs($0) > 0.2 }
        }
        return Double(changed.count) / Double(points.count)
    }
}
