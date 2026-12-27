import AppKit
import SwiftUI
import XCTest
@testable import WispMath

/// Runs the real views in a window that is never put on the screen. SwiftUI draws into a context of its own kind, so what
/// is right in a bitmap can be wrong there.
@MainActor
final class LiveViewTests: XCTestCase {
    private let size = CGSize(width: 640, height: 400)
    private let boards = [
        MathBoard(title: "Live").adding(#"T^2 = \frac{1}{2} T"#, note: "given"),
        MathBoard(title: "Live").adding(#"T^2 = \frac{1}{2} T"#, note: "given").adding(#"\lambda^2 = \tfrac12 \lambda"#, note: "on $v$"),
    ]

    override func setUp() async throws { await MathRenderer.warmUp() }

    func testAViewShowsWhatThePainterPaints() throws {
        let laidOut = MathBoardLayout.layout(boards[1], in: size)
        let renderer = ImageRenderer(content: MathBoardView(laidOut: laidOut, theme: .light, isStill: true))
        renderer.scale = 2
        let view = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        let painted = Pixels(1280, 800) {
            $0.scaleBy(x: 2, y: 2)
            MathBoardPainter(theme: .light, scene: .still(laidOut), cg: $0).paint()
        }
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(painted.context.makeImage()))
        XCTAssertLessThan(Self.difference(view, picture, inset: 40), 0.004)
    }

    func testABoardThatStreamsInEndsUpLikeItsStill() throws {
        let laidOut = boards.map { MathBoardLayout.layout($0, in: size) }
        let feed = Feed(laidOut[0])
        let window = hiddenWindow(Live(feed: feed))
        spin(0.05)
        feed.board = laidOut[1]
        spin(0.7)
        let still = hiddenWindow(MathBoardView(laidOut: laidOut[1], theme: .light, isStill: true))
        XCTAssertLessThan(Self.difference(try XCTUnwrap(picture(of: window)), try XCTUnwrap(picture(of: still))), 0.004)
    }

    func testAStageDoesItsOwnLayout() throws {
        let stage = hiddenWindow(MathBoardStage(board: boards[1], theme: .light))
        spin(0.9)
        let still = hiddenWindow(MathBoardView(laidOut: MathBoardLayout.layout(boards[1], in: size), theme: .light, isStill: true))
        XCTAssertLessThan(Self.difference(try XCTUnwrap(picture(of: stage)), try XCTUnwrap(picture(of: still))), 0.004)
    }

    // MARK: Helpers

    private final class Feed: ObservableObject {
        @Published var board: LaidOutMathBoard
        init(_ board: LaidOutMathBoard) { self.board = board }
    }

    private struct Live: View {
        @ObservedObject var feed: Feed
        var body: some View { MathBoardView(laidOut: feed.board, theme: .light) }
    }

    private func hiddenWindow(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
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
    private static func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, inset: Int = 0) -> Double {
        let points = stride(from: inset, to: a.pixelsWide - inset, by: 3).flatMap { x in stride(from: inset, to: a.pixelsHigh - inset, by: 3).map { (x, $0) } }
        let changed = points.filter { x, y in
            guard let one = a.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), let two = b.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return true }
            return [one.redComponent - two.redComponent, one.greenComponent - two.greenComponent, one.blueComponent - two.blueComponent].contains { abs($0) > 0.3 }
        }
        return Double(changed.count) / Double(points.count)
    }
}
