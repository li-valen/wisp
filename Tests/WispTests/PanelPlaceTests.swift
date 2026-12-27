import SwiftUI
import XCTest
@testable import Wisp

/// Where the panel goes, what it does when it is higher than the screen, and when it makes way.
@MainActor
final class PanelPlaceTests: XCTestCase {
    private let laptop = PanelPlace(area: CGRect(x: 0, y: 70, width: 1512, height: 879), icon: CGRect(x: 1200, y: 949, width: 24, height: 33))
    /// A projector, with the Dock at the bottom.
    private let projector = PanelPlace(area: CGRect(x: 0, y: 70, width: 1280, height: 625), icon: CGRect(x: 1180, y: 695, width: 24, height: 25))

    func testItHangsUnderTheIconInsideTheScreen() {
        XCTAssertEqual(laptop.frame(for: CGSize(width: 320, height: 500)), CGRect(x: 1052, y: 443, width: 320, height: 500))
        XCTAssertEqual(projector.frame(for: CGSize(width: 320, height: 500)).maxX, 1272, "8 points from the edge")
        let hidden = PanelPlace(area: laptop.area, icon: nil)
        XCTAssertEqual(hidden.frame(for: CGSize(width: 320, height: 500)).maxX, 1504, "in the corner when the icon has no room")
    }

    func testTheHighestPanelStaysOnTheScreen() {
        for place in [laptop, projector] {
            let frame = place.frame(for: CGSize(width: 320, height: place.mostHeight))
            XCTAssertTrue(place.area.contains(frame))
            XCTAssertGreaterThan(place.mostHeight, place.area.height - 20)
        }
    }

    // MARK: Making way

    func testItMovesAsideAndLeavesWhatIsPointedAtInView() throws {
        for place in [laptop, projector] {
            let panel = place.frame(for: CGSize(width: 320, height: 500))
            for x in stride(from: panel.minX - 50, through: min(panel.maxX + 50, place.area.maxX), by: 30) {
                let target = CGPoint(x: x, y: panel.midY)
                XCTAssertTrue(PanelPlace.isCovering(target, by: panel))
                let left = try XCTUnwrap(place.leftEdge(for: panel, beside: target), "\(x)")
                let moved = place.frame(for: panel.size, left: left)
                XCTAssertEqual(moved.minX, left, "\(x)")
                XCTAssertFalse(PanelPlace.isCovering(target, by: moved), "\(x)")
                XCTAssertTrue(place.area.contains(moved))
                let perch = Perch(target: target, label: "Save", screen: place.area)
                let reach = CompanionMetrics.bubbleReach * (perch.placement.side == .right ? 1 : -1)
                XCTAssertFalse(moved.contains(CGPoint(x: perch.center.x + reach / 2, y: perch.center.y)), "\(x): the label")
            }
        }
        XCTAssertFalse(PanelPlace.isCovering(CGPoint(x: 300, y: 300), by: laptop.frame(for: CGSize(width: 320, height: 500))))
    }

    // MARK: Too high

    private struct Parts: View {
        let mostHeight: CGFloat
        let rows: Int
        let onFooter: (CGRect) -> Void

        var body: some View {
            PanelStack(mostHeight: mostHeight, spacing: 10) {
                Color.red.frame(height: 40)
                ScrollView { VStack(spacing: 0) { ForEach(0 ..< rows, id: \.self) { _ in Color.green.frame(height: 30) } } }
                Color.blue.frame(height: 50).onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: onFooter)
            }
            .frame(width: 200)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    func testOnlyTheMiddleGivesWay() throws {
        for (most, rows, height) in [(CGFloat.infinity, 10, 410), (500, 10, 410), (300, 10, 300), (300, 3, 200)] as [(CGFloat, Int, CGFloat)] {
            var footer = CGRect.zero
            let host = NSHostingView(rootView: Parts(mostHeight: most, rows: rows) { footer = $0 })
            XCTAssertEqual(host.fittingSize.height, height, "\(rows) rows in \(most)")
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertEqual(footer, CGRect(x: 0, y: height - 50, width: 200, height: 50))
        }
    }

    // MARK: A new answer

    private final class Reply: ObservableObject { @Published var text = "" }

    private struct Answer: View {
        @ObservedObject var reply: Reply
        var body: some View { AnswerText(answer: reply.text).frame(width: 284) }
    }

    func testANewAnswerIsShownFromItsFirstLine() throws {
        func scroll(in view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(scroll).first }
        let reply = Reply()
        reply.text = String(repeating: "This is a long answer that goes on. ", count: 24)
        let host = NSHostingView(rootView: Answer(reply: reply))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 284, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        settle()
        let old = try XCTUnwrap(scroll(in: host))
        old.contentView.scroll(to: CGPoint(x: 0, y: 120))
        old.reflectScrolledClipView(old.contentView)
        settle()
        XCTAssertEqual(try XCTUnwrap(scroll(in: host)).contentView.bounds.minY, 120, accuracy: 1)
        reply.text = String(repeating: "And this is another one, which is longer still. ", count: 24)
        settle()
        XCTAssertEqual(try XCTUnwrap(scroll(in: host)).contentView.bounds.minY, 0, accuracy: 1)
    }
}
