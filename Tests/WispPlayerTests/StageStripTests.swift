import WispCanvas
import WispVisuals
import XCTest
@testable import WispPlayer

@MainActor
final class StageStripTests: PlayerTestCase {
    private let page = InkPage(size: StageRoom.paper(for: .plot), title: "Closing in")
    private var faces: [StripFace] {
        [.offer(.animation), .offer(.steps), .offer(.again), .asking, .failed]
            + [0, 0.3, 1].flatMap { part in Speed.allCases.map { .controls(.init(isRunning: part == 0.3, part: part, ticks: [0.5], speed: $0)) } }
    }

    /// Nothing about the card depends on the strip, so it must never need more room than the picture leaves for it.
    func testAllInkStaysInItsRoom() {
        for face in faces {
            let strip = StageStrip(on: page, face: face)
            let ink = strip.marks(.light).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
            XCTAssertTrue(strip.frame.insetBy(dx: -4, dy: -3).contains(ink), "\(face): \(ink) in \(strip.frame)")
            XCTAssertTrue(CGRect(origin: .zero, size: page.size).insetBy(dx: 8, dy: 4).contains(ink))
        }
    }

    func testTheCaptionEndsBeforeIt() throws {
        let scene = try scene(Self.offered)
        XCTAssertLessThanOrEqual(scene.captionFrame.maxX, StageStrip(on: scene.room.page).frame.minX)
    }

    func testEveryButtonIsLargeEnoughAndNoneLieOnEachOther() {
        for face in faces {
            let strip = StageStrip(on: page, face: face)
            let frames = [StripButton.play, .track, .speed].map(strip.frame).filter { !$0.isEmpty }
            XCTAssertTrue(frames.allSatisfy { $0.width >= 24 && $0.height >= 24 }, "\(face)")
            for (first, second) in zip(frames, frames.dropFirst()) { XCTAssertLessThan(first.intersection(second).width, 1) }
        }
        let bare = StageStrip(on: page)
        XCTAssertNil(bare.button(at: CGPoint(x: bare.frame.midX, y: bare.frame.midY)))
        XCTAssertTrue(bare.marks(.light).isEmpty)
    }

    func testTheKnobIsWhereThePointerIs() {
        let strip = StageStrip(on: page, face: .controls(.init(isRunning: false, part: 0)))
        let middle = CGPoint(x: (strip.track.start + strip.track.end) / 2, y: strip.frame.midY)
        XCTAssertEqual(strip.button(at: middle), .track)
        XCTAssertEqual(strip.part(at: middle), 0.5, accuracy: 1e-9)
        XCTAssertEqual(strip.part(at: CGPoint(x: -500, y: 0)), 0)
        XCTAssertEqual(strip.part(at: CGPoint(x: 5000, y: 0)), 1)
    }

    func testWordsCanBeRead() {
        let theme = CanvasTheme.light
        for paper in [theme.card, theme.paper, theme.paperShade] {
            XCTAssertGreaterThanOrEqual(theme.softInk.contrast(with: paper), 4.5)
            XCTAssertGreaterThanOrEqual(theme.coral.ink.contrast(with: paper), 4.5)
        }
    }

    func testAPageWithoutAFootHasNoStrip() {
        let strip = StageStrip(on: InkPage(size: CGSize(width: 300, height: 120), title: "Small"), face: .offer(.animation))
        XCTAssertTrue(strip.marks(.light).isEmpty)
        XCTAssertNil(strip.button(at: .zero))
    }
}
