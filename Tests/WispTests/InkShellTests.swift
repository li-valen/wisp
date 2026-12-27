import SwiftUI
import WispCanvas
import XCTest
@testable import Wisp

/// The companion and the panel in warm ink: the pen, the room the drawings take, and whether text on them can be read.
@MainActor
final class InkShellTests: XCTestCase {
    private let square = CGPath(rect: CGRect(x: 10, y: 10, width: 40, height: 40), transform: nil)

    // MARK: - Pen

    func testSameSeedDrawsSameStroke() {
        let pen = Pen(weight: 2)
        let first = PenStroke(around: square, pen: pen, seed: "a").path
        XCTAssertEqual(first, PenStroke(around: square, pen: pen, seed: "a").path)
        XCTAssertNotEqual(first, PenStroke(around: square, pen: pen, seed: "b").path)
    }

    func testDetailKeepsPlaceAndSize() {
        for detail in [1, 3, 5] as [CGFloat] {
            let box = PenStroke(around: square, pen: Pen(weight: 2, detail: detail), seed: "a").path.boundingBoxOfPath
            XCTAssertEqual(box.midX, 30, accuracy: 1.5, "detail \(detail)")
            XCTAssertEqual(box.width, 42, accuracy: 3, "detail \(detail)")
        }
    }

    func testWidenedStrokeCoversTheOriginal() {
        let line = PenStroke(along: [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 0)], pen: Pen(weight: 2, detail: 3), seed: "a")
        XCTAssertGreaterThan(line.widened(by: 4).path.boundingBoxOfPath.height, line.path.boundingBoxOfPath.height + 3)
    }

    func testMovedStrokeKeepsItsWeight() {
        let line = PenStroke(along: [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 0)], pen: Pen(weight: 2, detail: 3), seed: "a")
        let moved = line.moved { CGPoint(x: $0.x + 100, y: $0.y) }.path.boundingBoxOfPath
        XCTAssertEqual(moved.minX, line.path.boundingBoxOfPath.minX + 100, accuracy: 0.1)
        XCTAssertEqual(moved.height, line.path.boundingBoxOfPath.height, accuracy: 0.1)
    }

    // MARK: - Companion

    /// `Overlay` takes the companion out of a window once it is farther away than this.
    func testDrawingsStayWithinTheAura() {
        let moments = stride(from: 0.0, through: 1, by: 0.05)
        for part in moments {
            assertInAura(VoiceRing(loudness: part, swell: part * VoiceRing.swell, layer: .rim).path(in: .zero), "voice at \(part)")
            assertInAura(VoiceRing(loudness: 0, swell: part * VoiceRing.stillSwell, layer: .rim).path(in: .zero), "still voice at \(part)")
            assertInAura(SpeakingWaves.ink(at: part).rim, "speaking at \(part)")
            assertInAura(FlightStrokes.ink(speed: part).rim, "flying at \(part)")
        }
    }

    func testRingGrowsWithTheVoice() {
        let widths = [0, 0.25, 0.5, 0.75, 1].map { VoiceRing(loudness: $0, layer: .core).path(in: .zero).boundingRect.width }
        XCTAssertEqual(widths, widths.sorted())
        XCTAssertGreaterThan(widths[4], widths[0] + 12)
    }

    /// A side that curves inward, or not at all, gives a ring this small corners.
    func testRingIsRoundAtEveryLoudness() {
        for loudness in [0, 0.3, 0.6, 1.0] {
            for degrees in 0..<360 {
                func radius(_ offset: Double) -> Double {
                    VoiceReach.restingRadius + VoiceReach.reach(at: (Double(degrees) + offset) * .pi / 180, loudness: loudness)
                }
                let step = Double.pi / 180
                let slope = (radius(1) - radius(-1)) / (2 * step)
                let bend = (radius(1) - 2 * radius(0) + radius(-1)) / (step * step)
                let curvature = (radius(0) * radius(0) + 2 * slope * slope - radius(0) * bend) / pow(radius(0) * radius(0) + slope * slope, 1.5)
                XCTAssertGreaterThan(curvature, 0.5 / radius(0), "at \(degrees) degrees, loudness \(loudness)")
            }
        }
    }

    func testBubbleFitsOnTheStage() {
        XCTAssertLessThanOrEqual(CompanionMetrics.bubbleReach * 2, CompanionMetrics.stageSize.width)
        XCTAssertGreaterThanOrEqual(CompanionMetrics.bubbleGap, CompanionMetrics.auraRadius)
    }

    private func assertInAura(_ path: Path, _ moment: String, line: UInt = #line) {
        let radius = CompanionMetrics.auraRadius
        var farthest = 0.0
        path.forEach { element in
            switch element {
            case let .move(to: point), let .line(to: point), let .quadCurve(to: point, _), let .curve(to: point, _, _):
                farthest = max(farthest, hypot(point.x - radius, point.y - radius))
            case .closeSubpath: break
            }
        }
        XCTAssertGreaterThan(farthest, 0, "nothing was drawn: \(moment)", line: line)
        XCTAssertLessThanOrEqual(farthest, radius, moment, line: line)
    }

    // MARK: - Colors

    func testPaletteIsTheOwnersChoice() {
        XCTAssertEqual(Theme.coral, InkColor(0xFF6B4A).color)
        XCTAssertEqual(Theme.cream, InkColor(0xFFF4E8).color)
        XCTAssertEqual(Theme.plum, InkColor(0x2A1A2E).color)
        XCTAssertEqual(Theme.sage, InkColor(0x8FBF9F).color)
    }

    func testPanelTextIsReadable() {
        for ink in [CanvasTheme.light, .dark] {
            let pairs: [(String, InkColor, InkColor)] = [
                ("text on paper", ink.ink, ink.paper), ("text on the far corner", ink.ink, ink.paperShade),
                ("text on a card", ink.ink, ink.card), ("caption", ink.softInk, ink.paper), ("caption far", ink.softInk, ink.paperShade),
                ("hint in a field", ink.softInk, ink.card), ("hint in a field that is off", ink.softInk, ink.paperShade),
                ("sign on a mark", ink.onTint, ink.coral.tint), ("tick on a mark", ink.onTint, ink.sage.tint),
                ("coral button", ink.onTint, ink.accent), ("pressed button", ink.onTint, ink.ink.opacity(0.14).over(ink.accent)),
                ("chosen segment", ink.onTint, ink.apricot.tint),
            ]
            for (name, text, back) in pairs { XCTAssertGreaterThanOrEqual(text.contrast(with: back), 4.5, name) }
        }
    }

    func testEveryIconFitsItsSquare() {
        for glyph in InkGlyph.allCases {
            let box = glyph.drawing.boundingRect
            XCTAssertTrue(CGRect(x: 0, y: 0, width: InkGlyph.side, height: InkGlyph.side).contains(box), "\(glyph) takes \(box)")
        }
    }
}
