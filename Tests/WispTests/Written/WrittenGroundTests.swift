import Combine
import XCTest
@testable import Wisp

/// A written slip and what else of Wisp's is on the screen: the marks and boards of the same answer, and the panel. With the sound off the
/// person has to look at both.
@MainActor
final class WrittenGroundTests: XCTestCase {
    private static let sentence = "That number is the total of all the weeks above it, and it is larger than the one from the same month a year ago."
    private let screen = TwoDisplays.laptop.frame

    private func slip(isQuestion: Bool = false) throws -> WrittenVoice.Slip {
        .init(text: try XCTUnwrap(SlipText.pieces(of: Self.sentence).first), isQuestion: isQuestion)
    }

    /// Where the ember rests and where the slip lies, as `Overlay` has it.
    private func places(at pointer: CGPoint, on ground: WrittenGround) throws -> (ember: CGPoint, slip: CGRect) {
        let home = ground.home(beside: pointer, in: screen, clearOf: [])
        let look = CompanionMotion.resting(at: home).look(of: try slip(), saying: nil, home: home, in: screen, on: ground, after: nil, pointer: pointer)
        return (home, frame(of: look, beside: home))
    }

    private func frame(of look: WrittenSlip.Look, beside ember: CGPoint) -> CGRect {
        let (size, offset) = (look.slip.text.size, look.spot.offset)
        return CGRect(x: ember.x + offset.width - size.width / 2, y: ember.y - offset.height - size.height / 2, width: size.width, height: size.height)
    }

    /// What `Drawings` says is there once it has drawn this.
    private func ground(drawing answer: String, pointer: CGPoint, isQuestion: Bool = false) throws -> (WrittenGround, Drawings) {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { pointer })
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: answer) + drawings.finish()
        var last = WrittenGround()
        let watching = drawings.ground(under: Just(try slip(isQuestion: isQuestion))).sink { last = $0.ground }
        watching.cancel()
        return (last, drawings)
    }

    // MARK: What it keeps off

    func testItKeepsOffTheMarkAroundWhatWasAskedAbout() throws {
        let pointer = CGPoint(x: 700, y: 500)
        let (ground, drawings) = try ground(drawing: "@box 730 500 330 44 \"This one\"\n", pointer: pointer)
        XCTAssertEqual(ground.marks, drawings.screens.flatMap(\.lineAreas))
        XCTAssertEqual(ground.rooms, drawings.screens.flatMap(\.markedAreas))
        let (mark, slip) = (try XCTUnwrap(ground.marks.first), try places(at: pointer, on: ground).slip)
        XCTAssertLessThan(mark.intersection(slip).area / mark.area, 0.06)
    }

    /// "Keep that there", and the next answer is written beside it.
    func testItKeepsOffAMarkThatIsKept() throws {
        let pointer = CGPoint(x: 700, y: 500)
        let (_, drawings) = try ground(drawing: "@box 730 500 330 44 \"This one\"\n", pointer: pointer)
        let (area, room) = (drawings.screens.flatMap(\.lineAreas), drawings.screens.flatMap(\.markedAreas))
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(drawings.screens.flatMap(\.markedAreas), [])
        var last = WrittenGround()
        let watching = drawings.ground(under: Just(try slip())).sink { last = $0.ground }
        XCTAssertEqual(last.marks, area)
        XCTAssertEqual(last.rooms, room)
        drawings.wipeMarks()
        XCTAssertEqual(last.marks, [], "They took it away")
        watching.cancel()
    }

    func testItKeepsOffABoardBesideThePointer() throws {
        let (_, drawings) = try ground(drawing: "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Check the password\"\n@edge a b\n", pointer: .zero)
        let board = try XCTUnwrap(drawings.boards.first).frame
        XCTAssertGreaterThan(board.minX, 400, "It is somewhere on the right")
        for distance in [30.0, 72, 120] {
            for y in [board.minY + 40, board.midY, board.maxY - 40] {
                let place = try places(at: CGPoint(x: board.minX - distance, y: y), on: WrittenGround(papers: [board], cleared: [board]))
                XCTAssertFalse(place.slip.intersects(board), "\(distance) left of it at \(y)")
            }
        }
    }

    /// Whoever types a question leaves the pointer in the panel. A slip there would lie on Stop, on the switches and on the last answer.
    func testTheEmberStepsOutOfThePanelAndOfABoardToWrite() throws {
        // On some sides of these the ember has room, but no slip.
        let papers = [
            CGRect(x: 1140, y: 340, width: 340, height: 600), CGRect(x: 1100, y: 170, width: 320, height: 770), CGRect(x: 80, y: 340, width: 340, height: 600),
            CGRect(x: 24, y: 300, width: 620, height: 420), CGRect(x: 90, y: 60, width: 1300, height: 640),
        ]
        for paper in papers {
            for x in stride(from: paper.minX + 2, to: paper.maxX, by: 23) {
                for y in stride(from: paper.minY + 2, to: paper.maxY, by: 19) {
                    let (ember, slip) = try places(at: CGPoint(x: x, y: y), on: WrittenGround(papers: [paper], cleared: [paper]))
                    XCTAssertFalse(paper.contains(ember), "\(x) \(y)")
                    XCTAssertFalse(paper.intersects(slip), "\(x) \(y): \(slip)")
                    XCTAssertTrue(screen.contains(slip), "\(x) \(y): \(slip)")
                }
            }
        }
    }

    /// With both in the way, the mark is what the sentence is about.
    func testAMarkCountsMoreThanABoard() throws {
        let pointer = CGPoint(x: 700, y: 500), size = try slip().text.size
        let ember = CompanionMotion.home(beside: pointer, in: screen)
        let mark = CGRect(x: ember.x + 60, y: ember.y - 30, width: 40, height: 40)
        let board = CGRect(x: ember.x - 40 - size.width, y: 100, width: size.width, height: 700)
        let slip = try places(at: pointer, on: WrittenGround(marks: [mark], papers: [board])).slip
        XCTAssertFalse(slip.intersects(mark))
        XCTAssertTrue(slip.intersects(board))
    }

    /// There is no room on either side of the ember, but there is under it.
    func testBetweenABoardAndAMarkItGoesUnderTheEmber() throws {
        let ground = WrittenGround(
            marks: [CGRect(x: 890, y: 440, width: 180, height: 120)], papers: [CGRect(x: 24, y: 94, width: 630, height: 420)],
            cleared: [CGRect(x: 24, y: 94, width: 630, height: 420)]
        )
        let (ember, slip) = try places(at: CGPoint(x: 742, y: 510), on: ground)
        XCTAssertFalse(slip.intersects(ground.papers[0]), "\(slip)")
        XCTAssertFalse(slip.intersects(ground.marks[0]), "\(slip)")
        XCTAssertFalse(slip.intersects(CGRect(x: ember.x - 33, y: ember.y - 33, width: 66, height: 66)), "\(slip)")
        XCTAssertTrue(screen.contains(slip))
    }

    // MARK: It stays calm

    func testItDoesNotHopWhileThePointerMovesAlongAMark() throws {
        let ground = WrittenGround(marks: [CGRect(x: 640, y: 440, width: 330, height: 60)])
        var (last, changes): (WrittenSlip.Look?, Int) = (nil, 0)
        let slip = try slip()
        for x in (0 ..< 300).map({ 600 + Double($0) }) {
            // A hand is never quite still.
            for shake in [0.0, 3, -3, 1] {
                let pointer = CGPoint(x: x + shake, y: 500 + shake)
                let home = CompanionMotion.home(beside: pointer, in: screen)
                let look = CompanionMotion.resting(at: home).look(of: slip, saying: nil, home: home, in: screen, on: ground, after: last, pointer: pointer)
                if let last, !last.spot.isLike(look.spot) { changes += 1 }
                last = look
            }
        }
        XCTAssertLessThanOrEqual(changes, 2)
    }

    /// The ember glides out of the panel with the slip beside it.
    func testItDoesNotChangeSidesOnTheWay() throws {
        let panel = CGRect(x: 1140, y: 340, width: 340, height: 600), pointer = CGPoint(x: 1300, y: 600)
        let (slip, ground) = (try slip(), WrittenGround(papers: [panel], cleared: [panel]))
        let home = ground.home(beside: pointer, in: screen, clearOf: [])
        var motion = CompanionMotion.resting(at: CompanionMotion.home(beside: pointer, in: screen))
        var (last, sides): (WrittenSlip.Look?, [WrittenPlace.Spot]) = (nil, [])
        for _ in 0 ..< 120 {
            let look = motion.look(of: slip, saying: nil, home: home, in: screen, on: ground, after: last, pointer: pointer)
            if sides.last != look.spot { sides += [look.spot] }
            (last, motion) = (look, motion.advanced(by: 1.0 / 60, home: home, isMotionReduced: false))
        }
        XCTAssertEqual(sides.count, 1)
        XCTAssertEqual(motion.position, home)
    }

    // MARK: When it is looked up

    func testNothingIsLookedUpWhileNothingIsWritten() throws {
        let (drawings, slips) = (Drawings(displays: { TwoDisplays.all }, pointer: { .zero }), CurrentValueSubject<WrittenVoice.Slip?, Never>(nil))
        var (looks, seen): (Int, [WrittenGround]) = (0, [])
        drawings.panelFrame = {
            looks += 1
            return CGRect(x: 1140, y: 340, width: 340, height: 600)
        }
        let watching = drawings.ground(under: slips).sink { seen += [$0.ground] }
        defer { watching.cancel() }
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        looks = 0  // a question looks whether the pointer is on the panel
        _ = drawings.words(in: "@circle 800 450 100 50 \"Here\"\n")
        XCTAssertEqual(looks, 0)
        _ = drawings.words(in: "@board flow \"Login\"\n@node a \"Sign in\" start\n")  // which looks for a place beside the panel
        XCTAssertEqual(seen, [WrittenGround()])
        slips.value = try slip()
        XCTAssertEqual(seen.last?.marks.count, 1)
        XCTAssertEqual(seen.last?.papers.count, 2)
        _ = drawings.words(in: "@circle 300 450 100 50 \"There\"\n")
        XCTAssertEqual(seen.last?.marks.count, 2, "A mark that comes while the slip stands there")
        slips.value = nil
        XCTAssertEqual(seen.last, WrittenGround())
    }

    /// The person's own words only stand there for a moment. The ember stays where they ask.
    func testTheQuestionDoesNotSendTheEmberAway() throws {
        let answer = "@board flow \"Login\"\n@node a \"Sign in\" start\n"
        let asked = try ground(drawing: answer, pointer: .zero, isQuestion: true).0
        XCTAssertEqual(asked.papers.count, 1)
        XCTAssertEqual(asked.cleared, [])
        XCTAssertEqual(try ground(drawing: answer, pointer: .zero).0.cleared.count, 1)
    }
}
