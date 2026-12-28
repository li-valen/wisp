import SwiftUI
import XCTest
@testable import WispCanvas

/// When a plane moves, and that nothing runs once it is still.
@MainActor
final class PlaneViewTests: XCTestCase {
    private func plane(_ lines: String) -> LaidOutPlane { PlaneLayout.layout(live("@board plane \"t\"\n" + lines).math, in: PlaneLayoutTests.usual) }

    // MARK: Over time

    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func show(_ plane: LaidOutPlane, after last: PlaneShow? = nil, at time: TimeInterval = 0, isStill: Bool = false) -> PlaneShow {
        PlaneShow(plane, after: last, resting: nil, displayScale: 1, isStill: isStill, at: start.addingTimeInterval(time))
    }

    private func moment(_ show: PlaneShow, _ time: TimeInterval) -> Double { show.moment(at: start.addingTimeInterval(time)) }

    func testMovesOnceWhenTheMatrixArrives() {
        let show = show(plane("@matrix 2 1 1 3"))
        let lead = PlaneShow.fade + PlaneShow.pause
        XCTAssertEqual([moment(show, 0), moment(show, lead)], [0, 0])
        XCTAssertEqual(moment(show, lead + 0.8), 0.5, accuracy: 1e-9)
        XCTAssertEqual([moment(show, lead + 1.6), moment(show, 60)], [1, 1])
        XCTAssertEqual(show.end.timeIntervalSince(start), lead + 1.6, accuracy: 1e-9)
    }

    /// The finished plane is there first, and makes way for the start. It never winds back.
    func testGoesOnFromTheFinishedPicture() {
        let plane = plane("@matrix 2 1 1 3"), end = PlaneInk(plane, .light).picture(at: 1, displayScale: 1)
        let show = PlaneShow(plane, after: nil, resting: end, displayScale: 1, isStill: false, at: start)
        XCTAssertNotNil(show.old)
        XCTAssertEqual(moment(show, 0), 0)
        XCTAssertEqual(show.arrival(at: start).old, 1)
        XCTAssertEqual(show.arrival(at: start.addingTimeInterval(PlaneShow.fade)).old, 0)
        XCTAssertEqual(moment(show, 60), 1)
    }

    func testWhatComesLaterJoinsInAndANewMatrixStartsAnew() {
        let first = show(plane("@matrix 2 1 1 3"))
        let focused = show(plane("@matrix 2 1 1 3\n@focus eigen"), after: first, at: 1)
        XCTAssertEqual(moment(focused, 1), moment(first, 1), "a highlight does not start it again")
        XCTAssertEqual(focused.arrival(at: start.addingTimeInterval(1)).new, 1, "and is there at once")
        let late = show(plane("@matrix 2 1 1 3\n@focus area"), after: focused, at: 9)
        XCTAssertEqual(moment(late, 9), 1)
        XCTAssertEqual(late.arrival(at: start.addingTimeInterval(9)).new, 0, "on a plane at rest it fades in")
        XCTAssertNotNil(late.old)
        let next = show(plane("@matrix 0 1 1 0"), after: late, at: 20)
        XCTAssertEqual(moment(next, 20), 0)
        XCTAssertEqual(moment(next, 23), 1)
    }

    /// To follow a vector is what its line is for, whether or not the view has room for it already.
    func testANewVectorIsCarriedAlong() {
        let first = show(plane("@matrix 2 1 1 3"))
        for vector in ["1 1", "1 2", "3 3", "0 1"] {
            let added = show(plane("@matrix 2 1 1 3\n@vector \(vector) \"w\""), after: first, at: 10)
            XCTAssertEqual([moment(added, 10), moment(added, 10 + PlaneShow.fade), moment(added, 13)], [0, 0, 1], vector)
            let focused = show(plane("@matrix 2 1 1 3\n@vector \(vector) \"w\"\n@focus w"), after: added, at: 11)
            XCTAssertEqual(moment(focused, 11.5), moment(added, 11.5), "a highlight joins in")
            let later = show(plane("@matrix 2 1 1 3\n@vector \(vector) \"w\"\n@focus eigen"), after: focused, at: 20)
            XCTAssertEqual(moment(later, 20), 1, "and starts nothing")
            let changed = show(plane("@matrix 2 1 1 3\n@vector -1 1 \"w\"\n@focus eigen"), after: later, at: 30)
            XCTAssertEqual([moment(changed, 30), moment(changed, 33)], [0, 1], "one that changes is a new one")
        }
        let moving = show(plane("@matrix 2 1 1 3\n@vector 1 1 \"w\""), after: first, at: 1)
        XCTAssertEqual(moment(moving, 1.5), moment(first, 1.5), "one that comes while the plane moves joins in")
        // A highlight just before it does not keep it from moving.
        let fading = show(plane("@matrix 2 1 1 3\n@focus area"), after: first, at: 10)
        XCTAssertEqual(moment(show(plane("@matrix 2 1 1 3\n@vector 1 1 \"w\""), after: fading, at: 10.1), 10.2), 0)
        let still = show(plane("@matrix 2 1 1 3\n@vector 1 1 \"w\""), after: first, at: 10, isStill: true)
        XCTAssertEqual(moment(still, 10), 1, "and with Reduce Motion it fades in where it ends")
    }

    func testIsPlayedAgainWhenAskedAndOnlyThen() {
        let first = show(plane("@matrix 2 1 1 3"))
        let again = show(first.plane.replayed(), after: first, at: 10)
        XCTAssertEqual([moment(again, 10), moment(again, 13)], [0, 1])
        let relaid = show(plane("@matrix 2 1 1 3\n@focus eigen"), after: again, at: 20)
        XCTAssertEqual(moment(relaid, 20), 1, "a new layout knows nothing of the replay, and must not start one")
    }

    func testWithReduceMotionNothingEverMoves() {
        let show = show(plane("@matrix 2 1 1 3"), isStill: true)
        for time in [0, 0.1, 0.5, 3] { XCTAssertEqual(moment(show, time), 1) }
        XCTAssertEqual(show.end.timeIntervalSince(start), PlaneShow.fade, accuracy: 1e-9)
    }

    /// Two still pictures, the start and then the end, so that a request to see it again has an answer.
    func testWithReduceMotionAReplayShowsTheStartAndThenTheEnd() {
        let first = show(plane("@matrix 2 1 1 3"), isStill: true)
        let again = show(first.plane.replayed(), after: first, at: 5, isStill: true)
        let length = again.end.timeIntervalSince(start) - 5
        XCTAssertEqual(length, PlaneShow.fade * 2 + PlaneShow.glance, accuracy: 1e-9)
        func arrival(_ time: TimeInterval) -> (new: Double, old: Double) { again.arrival(at: start.addingTimeInterval(5 + time)) }
        for step in 0 ... 60 {
            let time = Double(step) / 60 * length * 1.2
            XCTAssertTrue([0, 1].contains(moment(again, 5 + time)), "nothing is ever on the way")
            XCTAssertTrue(arrival(time).new == 1 || arrival(time).old == 1, "one of the two is always all there, at \(time)")
        }
        XCTAssertNotNil(again.old)
        XCTAssertEqual(arrival(0).new, 0, "the end is what was there")
        XCTAssertEqual([moment(again, 5 + length / 2), arrival(length / 2).new, arrival(length / 2).old], [0, 1, 0], "then only the start")
        XCTAssertLessThan(arrival(length - 0.001).new, 0.05, "which leaves again")
        XCTAssertEqual([moment(again, 5 + length + 0.001), arrival(length + 0.001).new], [1, 1], "and the end stays")
        let twice = show(again.plane.replayed(), after: again, at: 5.5, isStill: true)
        XCTAssertEqual(twice.end, again.end, "asked twice, it does not begin anew")
    }

    func testTheOldDrawingStaysUntilTheNewOneIsThere() {
        let show = show(plane("@matrix 2 1 1 3"))
        for step in 0 ... 40 {
            let (new, old) = show.arrival(at: start.addingTimeInterval(Double(step) / 40 * PlaneShow.fade))
            XCTAssertTrue(new == 1 || old == 1, "\(step)")
        }
        XCTAssertEqual(show.arrival(at: start.addingTimeInterval(1)).old, 0)
    }

    // MARK: Live

    private final class Feed: ObservableObject {
        @Published var plane: LaidOutPlane
        var frames = 0
        init(_ plane: LaidOutPlane) { self.plane = plane }
    }

    private struct Live: View {
        @ObservedObject var feed: Feed
        let isStill: Bool
        var body: some View {
            PlaneStage(plane: feed.plane, progress: nil, isMotionReduced: isStill) { feed.frames += 1 }
                .frame(width: feed.plane.size.width, height: feed.plane.size.height)
        }
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func picture(of view: NSView?) throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(view)
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    /// A window that is never put on the screen.
    private func hiddenWindow(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: PlaneLayoutTests.usual), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let size = PlaneLayoutTests.usual
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading).background(CanvasTheme.light.paper.color))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        let points = stride(from: 0, to: a.pixelsWide, by: 3).flatMap { x in stride(from: 0, to: a.pixelsHigh, by: 3).map { (x, $0) } }
        let changed = points.filter { x, y in abs((a.colorAt(x: x, y: y)?.greenComponent ?? 0) - (b.colorAt(x: x, y: y)?.greenComponent ?? 0)) > 0.2 }
        return Double(changed.count) / Double(points.count)
    }

    /// Runs the clock until something holds. The Mac may be busy, so a fixed wait would prove nothing.
    private func wait(for reason: String, _ isTrue: () -> Bool) {
        let end = Date(timeIntervalSinceNow: 20)
        while !isTrue(), end.timeIntervalSinceNow > 0 { spin(0.02) }
        XCTAssertTrue(isTrue(), reason)
    }

    /// Waits until the motion has to be over and no frame came for a while.
    private func waitForRest(_ feed: Feed) {
        spin(PlaneShow.fade + PlaneShow.pause * 2 + PlaneMotion.duration)
        var last = -1
        wait(for: "it came to rest") {
            let isStill = feed.frames == last
            last = feed.frames
            if !isStill { spin(0.6) }
            return isStill
        }
    }

    private func still(_ plane: LaidOutPlane) throws -> NSBitmapImageRep {
        let stage = PlaneStage(plane: plane, progress: 1, isMotionReduced: false)
        return try picture(of: hiddenWindow(stage.frame(width: plane.size.width, height: plane.size.height)).contentView)
    }

    func testTheClockStopsAndLeavesThePictureOfTheEnd() throws {
        let feed = Feed(plane("@vector 1 2 \"v\"\n@matrix 2 1 1 3"))
        let (start, window) = (Date.now, hiddenWindow(Live(feed: feed, isStill: false)))
        wait(for: "it moves") { feed.frames > 1 }
        wait(for: "it is half way") { feed.frames > 100 || feed.frames > 1 && Date.now > start.addingTimeInterval(1.2) }
        let moving = try picture(of: window.contentView)
        if let folder = ProcessInfo.processInfo.environment["PLANE_SHOTS"] {
            try moving.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "live-moving.png"))
        }
        waitForRest(feed)
        let (frames, rest) = (feed.frames, try picture(of: window.contentView))
        spin(1)
        XCTAssertEqual(feed.frames, frames, "nothing is drawn once it is still")
        XCTAssertLessThan(difference(rest, try still(feed.plane)), 0.002)
        XCTAssertGreaterThan(difference(moving, rest), 0.004)

        feed.plane = feed.plane.replayed()
        wait(for: "it is played again") { feed.frames > frames }
        waitForRest(feed)
        let after = feed.frames
        spin(0.5)
        XCTAssertEqual(feed.frames, after)
        XCTAssertLessThan(difference(rest, try picture(of: window.contentView)), 0.002, "and ends where it did")
    }

    func testWithReduceMotionTheEndIsThereAtOnce() throws {
        let feed = Feed(plane("@matrix 2 1 1 3"))
        let window = hiddenWindow(Live(feed: feed, isStill: true))
        waitForRest(feed)
        let frames = feed.frames
        XCTAssertLessThan(difference(try picture(of: window.contentView), try still(feed.plane)), 0.002)
        spin(0.5)
        XCTAssertEqual(feed.frames, frames)
        let end = try picture(of: window.contentView)
        feed.plane = feed.plane.replayed()
        wait(for: "the start is there") { feed.frames > frames && (try? difference(end, picture(of: window.contentView))) ?? 0 > 0.004 }
        waitForRest(feed)
        XCTAssertLessThan(difference(end, try picture(of: window.contentView)), 0.002, "and then the end again")
    }

    // MARK: Pictures

    /// `PLANE_SHOTS=<folder>` keeps the eight planes at three moments, and as they are with Reduce Motion. Wisp only shows them on
    /// cream paper. The ink can do plum paper too, and is rendered on it as well.
    func testRenderTheEight() throws {
        guard let folder = ProcessInfo.processInfo.environment["PLANE_SHOTS"] else { throw XCTSkip("Set PLANE_SHOTS to a folder") }
        for (index, lines) in PlaneLayoutTests.eight.enumerated() {
            let plane = plane(lines)
            let reduced = show(plane, isStill: true).moment(at: start)
            for (name, theme) in [("light", CanvasTheme.light), ("dark", .dark)] {
                let pictures = try [0, 0.5, 1, reduced].map { try XCTUnwrap(PlaneInk(plane, theme).picture(at: $0, displayScale: 2)) }
                let strip = HStack(spacing: 8) {
                    ForEach(pictures.indices, id: \.self) { index in
                        Image(decorative: pictures[index].image, scale: 2).offset(x: pictures[index].frame.minX, y: pictures[index].frame.minY)
                            .frame(width: plane.size.width, height: plane.size.height, alignment: .topLeading).background(theme.paper.color)
                    }
                }
                let renderer = ImageRenderer(content: strip)
                renderer.scale = 2
                let png = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:])
                try XCTUnwrap(png).write(to: URL(filePath: folder).appending(path: "eight-\(index + 1)-\(name).png"))
            }
        }
    }
}
