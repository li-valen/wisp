import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

/// Axes are there to read something off. Behind a drawing they say nothing.
final class BareAxesTests: XCTestCase {
    private static let head = "@board plot \"How a drop bends light\" -5..4 -5..3\n"
    private static let drawing = head + """
    @put d circle 0,0 2 "drop"
    @put a arrow -5,1.7 -1,1.7 "sunlight" apricot
    @put b line -1,1.7 1.9,0.7 "bends"
    @put r arrow 0.4,-2 -2.6,-4.6 "out"

    """

    private func ids(_ scene: StageScene) -> [String] { scene.still.map(\.id) }
    private func axes(_ scene: StageScene) -> Bool { ids(scene).contains("@ground") }

    func testADrawingHasNone() throws {
        let scene = try stageScene(Self.drawing)
        XCTAssertFalse(axes(scene))
        XCTAssertFalse(ids(scene).contains("@numbers"))
        XCTAssertEqual(scene.under.count, scene.still.filter { !$0.id.hasPrefix("@") }.flatMap(\.marks).count, "Nor while something plays")
        for shape in ["polygon 0,0 1,0 1,1", "blob 0,0 1,0 1,1", "path 0,0 1,0 1,1", "text 1,1 \"here\"", "angle 1,0 0,0 0,1", "arrow 1,1 2,2", "0.5"] {
            XCTAssertFalse(axes(try board("s " + shape)), shape)
        }
    }

    func testWhateverIsMeasuredHasThem() throws {
        for thing in ["f x^2", "h 0.5 \"h\"", "P 1,2", "s 1/n 1..9", "c cos(t),sin(t) 0..2pi", "q x^2+y^2=1", "F -y,x", "a area x 0..2", "b bars x 0..2 4", "u arrow 2,1", "v arrow 0,0 2,1", "w span 1,1"] {
            let scene = try board(thing)
            XCTAssertTrue(axes(scene) && ids(scene).contains("@numbers"), thing)
        }
        XCTAssertTrue(axes(try stageScene(Self.drawing + "@axis \"meters\" \"\"")), "They have a name")
    }

    /// They come as something new, which is inked in, and everything else is where it was.
    func testTheyComeWithTheFirstThingThatIsMeasured() throws {
        let before = try stageScene(Self.drawing + "This is a drop.\n"), after = try stageScene(Self.drawing + "This is a drop.\n@put f x/2 \"f\"\nAnd this a curve.\n")
        XCTAssertFalse(axes(before))
        XCTAssertTrue(axes(after))
        XCTAssertEqual(before.room, after.room)
        let (old, new) = (Dictionary(uniqueKeysWithValues: before.still.map { ($0.id, $0.marks.map(\.bounds)) }), Dictionary(uniqueKeysWithValues: after.still.map { ($0.id, $0.marks.map(\.bounds)) }))
        for (id, bounds) in old where id != "@halos" { XCTAssertEqual(new[id], bounds, id) }
    }

    func testTheyStayOnceTheyAreThere() throws {
        XCTAssertTrue(axes(try stageScene(Self.drawing + "@put f x/2\nA curve.\n@put f gone\n")))
    }

    /// What says how far something was turned is no number of an axis.
    func testTheAngleOfATurnIsThereAllTheSame() throws {
        let scene = try stageScene("@board plot \"A\" -3..3 -2..2 play\n@put s polygon 0,1.5 -1.3,-0.75 1.3,-0.75 lilac\n@move turn s 120")
        XCTAssertEqual(scene.still.first { $0.id == "@numbers" }?.marks.count, 1)
    }
}
