import AppKit
import DiagramFixtures
import SwiftUI
import XCTest
@testable import WispDiagram

/// Runs the real view in a window that is never put on the screen.
@MainActor
final class LiveViewTests: XCTestCase {
    private let size = CGSize(width: 480, height: 300)

    private func layout(_ diagram: Diagram) -> LaidOutDiagram {
        DiagramLayout.layout(diagram, in: size, typesetter: PlainTypesetter())
    }

    func testADiagramThatStreamsInEndsUpLikeItsStill() throws {
        let moments = DiagramFixture.triangle.prefixes.map(layout)
        let feed = Feed(moments[0])
        let window = hiddenWindow(Live(feed: feed))
        for next in moments {
            feed.board = next
            spin(0.03)
        }
        feed.board = try XCTUnwrap(moments.last).settled()
        spin(0.05)
        let moving = try XCTUnwrap(picture(of: window))
        spin(0.6)
        let live = try XCTUnwrap(picture(of: window))
        let still = hiddenWindow(DiagramView(laidOut: feed.board, progress: .complete, isDark: false))
        XCTAssertLessThan(difference(live, try XCTUnwrap(picture(of: still))), 0.002)
        XCTAssertGreaterThan(difference(moving, live), 0.002, "it glides to its final size")
    }

    // MARK: Helpers

    private final class Feed: ObservableObject {
        @Published var board: LaidOutDiagram
        init(_ board: LaidOutDiagram) { self.board = board }
    }

    private struct Live: View {
        @ObservedObject var feed: Feed
        var body: some View { DiagramView(laidOut: feed.board, isDark: false) }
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
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        let points = stride(from: 0, to: a.pixelsWide, by: 3).flatMap { x in stride(from: 0, to: a.pixelsHigh, by: 3).map { (x, $0) } }
        let changed = points.filter { x, y in
            guard let one = a.colorAt(x: x, y: y), let two = b.colorAt(x: x, y: y) else { return true }
            let gaps = [one.redComponent - two.redComponent, one.greenComponent - two.greenComponent, one.blueComponent - two.blueComponent]
            return gaps.contains { abs($0) > 0.15 }
        }
        return Double(changed.count) / Double(points.count)
    }
}
