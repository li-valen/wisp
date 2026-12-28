import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

/// Reads an answer the way the app does.
func reel(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> Reel {
    var splitter = VisualSplitter()
    let visual = (splitter.feed(answer) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
    XCTAssertEqual(visual.unread, [], file: file, line: line)
    let reel = Reel(try XCTUnwrap(visual.stage, file: file, line: line))
    XCTAssertEqual(reel.problems, [], file: file, line: line)
    return reel
}

/// The board with the axes from -4 to 4 and -3 to 3, and these things on it.
func board(_ things: String..., file: StaticString = #filePath, line: UInt = #line) throws -> StageScene {
    try stageScene("@board plot \"Test\" -4..4 -3..3\n" + things.map { "@put " + $0 }.joined(separator: "\n"), file: file, line: line)
}

func stageScene(_ answer: String, file: StaticString = #filePath, line: UInt = #line) throws -> StageScene {
    StageScene(try reel(answer, file: file, line: line), painters: [PlotPainter()])
}

func brush(x: ClosedRange<Double> = -4 ... 4, y: ClosedRange<Double> = -3 ... 3, axes: (String, String) = ("", ""), kind: StageKind = .plot) -> Brush {
    let room = StageRoom(Stage(kind: kind, title: "Test"), view: StageView(x: x, y: y), paper: StageRoom.paper(for: kind))
    return Brush(room: room, theme: .light, xName: axes.0, yName: axes.1)
}

extension StageScene {
    func ink(_ id: String) -> [InkMark] { still.first { $0.id == id }?.marks ?? [] }

    /// The curve or path of this name, traced on the paper of the scene.
    func traced(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> TracedCurve {
        let form = try XCTUnwrap(reel.still.figure(id)?.form, file: file, line: line)
        switch form {
        case let .graph(graph): return CurveTracer.traced(graph, in: room)
        case let .trail(trail): return CurveTracer.traced(trail, in: room)
        default: throw NoCurve()
        }
    }
}

struct NoCurve: Error {}
