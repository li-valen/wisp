import Combine
import XCTest
@testable import Wisp

/// With the sound off, the one sentence that goes with a text stands on a slip beside the ember. It must not lie on the text, whatever size that gets.
@MainActor
final class WrittenBesideTextTests: XCTestCase {
    private let screen = TwoDisplays.laptop.frame
    private let sentence = "It has everything for a week in the mountains, and the things that you would have to buy first are at the end."

    private func lines(_ range: ClosedRange<Int>) -> String { range.map { "@text \"- Thing number \($0) that has to come along\"\n" }.joined() }

    private func places(at pointer: CGPoint, on ground: WrittenGround, after last: WrittenSlip.Look? = nil) throws -> (ember: CGPoint, slip: CGRect, look: WrittenSlip.Look) {
        let slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: sentence).first), isQuestion: false)
        let home = ground.home(beside: pointer, in: screen, clearOf: [])
        let look = CompanionMotion.resting(at: home).look(of: slip, saying: nil, home: home, in: screen, on: ground, after: last, pointer: pointer)
        let (size, offset) = (slip.text.size, look.spot.offset)
        let frame = CGRect(x: home.x + offset.width - size.width / 2, y: home.y - offset.height - size.height / 2, width: size.width, height: size.height)
        return (home, frame, look)
    }

    /// The boards are looked up again each time one of them has changed.
    private func follow(_ drawings: Drawings, _ look: @escaping (WrittenGround) throws -> Void) throws -> AnyCancellable {
        let slip = WrittenVoice.Slip(text: try XCTUnwrap(SlipText.pieces(of: sentence).first), isQuestion: false)
        return drawings.ground(under: Just(slip)).sink { slip in
            do { try look(slip.ground) } catch { XCTFail("\(error)") }
        }
    }

    func testItKeepsOffATextThatGrows() throws {
        for pointer in [CGPoint(x: 120, y: 500), CGPoint(x: 700, y: 500), CGPoint(x: 1300, y: 860)] {
            let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { pointer })
            _ = drawings.begin(question: "Write me a packing list", on: TwoDisplays.pictures(), isDrawing: true)
            var (last, looks): (WrittenSlip.Look?, Int) = (nil, 0)
            let watching = try follow(drawings) { [self] ground in
                XCTAssertEqual(ground.papers, ground.cleared)
                let (ember, slip, look) = try places(at: pointer, on: ground, after: last)
                (last, looks) = (look, looks + 1)
                for paper in ground.papers { XCTAssertFalse(paper.contains(ember), "\(ember) in \(paper)") }
                // Two sheets leave no place that is large enough on a laptop. Then a corner of them has to do, for as long as one sentence is read.
                let hidden = ground.papers.map { $0.intersection(slip).area }.reduce(0, +), paper = ground.papers.map(\.area).reduce(0, +)
                XCTAssertLessThanOrEqual(hidden, ground.papers.count == 1 ? 0 : paper * 0.01, "\(slip) on \(ground.papers), with the pointer at \(pointer)")
                XCTAssertTrue(screen.contains(slip), "\(slip)")
            }
            _ = drawings.words(in: "@board text \"Trip\"\n")
            for end in stride(from: 5, through: 60, by: 5) { _ = drawings.words(in: lines(end - 4 ... end)) }
            _ = drawings.finish()
            XCTAssertEqual(drawings.boards.count, 2)
            XCTAssertGreaterThan(looks, 3, "it grew on the way")
            watching.cancel()
        }
    }

    /// Once the sheets have their places, nobody moves the slip any more.
    func testItStaysWhileATextChangesInItsPlace() throws {
        let pointer = CGPoint(x: 120, y: 500), drawings = Drawings(displays: { TwoDisplays.all }, pointer: { pointer })
        _ = drawings.begin(question: "Write me a packing list", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board text \"Trip\"\n" + lines(1 ... 8))
        var spots: [WrittenPlace.Spot] = [], last: WrittenSlip.Look?
        let watching = try follow(drawings) { [self] ground in
            let look = try places(at: pointer, on: ground, after: last).look
            (last, spots) = (look, spots.last == look.spot ? spots : spots + [look.spot])
        }
        _ = drawings.words(in: "@text 3 \"- Another thing\"\n@text 5 \"- And one more\"\n") + drawings.finish()
        XCTAssertEqual(spots.count, 1)
        watching.cancel()
    }
}
