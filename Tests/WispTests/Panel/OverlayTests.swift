import AppKit
import XCTest
@testable import Wisp

/// Hiding and showing the companion itself, on made-up screens. No window opens here.
@MainActor
final class OverlayTests: ShortcutAppCase {
    private final class NotedStage: CompanionStage {
        let frame: CGRect
        let model: CompanionModel
        private(set) var isOpen = false
        private(set) var placed = 0

        init(_ frame: CGRect, _ model: CompanionModel) { (self.frame, self.model) = (frame, model) }

        func show() { isOpen = true }
        func close() { isOpen = false }
        func place(at center: CGPoint, opacity: Double) { placed += 1 }
    }

    private var stages: [NotedStage] = []

    private func overlay(_ app: AppState) -> Overlay {
        let overlay = Overlay(state: app, screens: { TwoDisplays.all.map(\.frame) }) { frame, model in
            let stage = NotedStage(frame, model)
            self.stages += [stage]
            return stage
        }
        app.overlay = overlay
        return overlay
    }

    /// Somewhere that it has to fly to, wherever the pointer of this Mac is now.
    private var farAway: CGPoint {
        let pointer = NSEvent.mouseLocation, corners = [CGPoint(x: 200, y: 200), CGPoint(x: 3600, y: 900)]
        return corners.max { hypot($0.x - pointer.x, $0.y - pointer.y) < hypot($1.x - pointer.x, $1.y - pointer.y) } ?? .zero
    }

    func testHiddenItHasNoWindowsAndNobodyWaitsForIt() async throws {
        let app = try app(), overlay = overlay(app)
        XCTAssertEqual(overlay.fly(to: farAway, label: "Save"), 0, "It was never shown")
        overlay.show()
        XCTAssertEqual(stages.map(\.isOpen), [true, true])
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { XCTAssertGreaterThan(overlay.fly(to: farAway, label: "Save"), 0) }
        app.isHidden = true
        XCTAssertEqual(stages.map(\.isOpen), [false, false])
        XCTAssertEqual(overlay.fly(to: farAway, label: "Save"), 0)
        let placed = stages.map(\.placed)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(stages.map(\.placed), placed, "Nothing moves any more")
        await app.shutdown()
    }

    func testItComesBackBesideThePointer() async throws {
        let app = try app(), overlay = overlay(app)
        overlay.show()
        overlay.fly(to: farAway, label: "Save")
        app.isHidden = true
        app.isHidden = false
        XCTAssertEqual(stages.map(\.isOpen), [false, false, true, true])
        let model = try XCTUnwrap(stages.last?.model)
        XCTAssertFalse(model.isPointing)
        XCTAssertNil(model.bubble)
        app.isHidden = false
        XCTAssertEqual(stages.count, 4, "It is there already")
        app.isHidden = true
        await app.shutdown()
    }

    /// Old news stay away. Why the last question failed is still true.
    func testWhatWasShownMeanwhile() async throws {
        let app = try app(), overlay = overlay(app)
        overlay.show()
        let model = try XCTUnwrap(stages.first?.model)
        app.notice = "Copied."
        XCTAssertEqual(model.bubble?.text, "Copied.")
        app.isHidden = true
        XCTAssertNil(model.bubble)
        app.notice = "Nothing was copied."
        XCTAssertNil(model.bubble)
        app.isHidden = false
        XCTAssertNil(model.bubble)
        app.isHidden = true
        app.fail("The connection was lost.")
        XCTAssertNil(model.bubble)
        app.isHidden = false
        XCTAssertEqual(model.bubble?.text, "The connection was lost.")
        app.isHidden = true
        await app.shutdown()
    }
}
