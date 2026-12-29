import CoreGraphics
import Foundation
import WispCanvas

/// A stage as ink. It paints what never moves once, and the rest for each frame.
///
///     let scene = StageScene(reel, painters: [PlotPainter(), LinearPainter(), SketchPainter()])
///     scene.still                    // everything, for the still picture, by thing
///     scene.under                    // what stays as it is during a play, below everything that moves. Keep it, it is made anew each time
///     scene.traces                   // the next layer, which only fades: where things are going
///     scene.moving(at: time)         // all the rest, 60 times a second
public struct StageScene: Sendable {
    /// How strongly the finished picture shows through while something is still on its way to it.
    private static let trace: CGFloat = 0.2
    /// Seconds at the end in which the traces go, so that the last moment is the finished picture and nothing else.
    static let leaving = 0.3

    public let reel: Reel
    /// What cannot be read, worked out or drawn. For Claude, with the next question.
    public let problems: [StageProblem]
    let painting: Painting
    let names: NameSheet
    /// The seats of names while things move, worked out when they are needed first.
    let play: Later<NamePlay>
    private let ground: [InkMark]
    /// Every id in the order they are drawn in: the squares of a matrix, areas, filled shapes, drawings, lines, and dots on top. Among equals, that of their
    /// arrival.
    private let drawn: [String]
    /// Where the first one that moves is among those.
    private let firstMover: Int
    /// The lines and fills of the finished picture, by thing.
    private let finished: [String: [InkMark]]

    public var brush: Brush { painting.brush }
    public var lower: Brush? { painting.lower }
    public var room: StageRoom { painting.brush.room }

    /// `paper` is `StageRoom.paper(for:)` unless a film wants another size.
    public init(_ reel: Reel, paper: CGSize? = nil, theme: CanvasTheme = .light, painters: [any StagePainter]) {
        let (still, stage) = (reel.still, reel.stage)
        let painting = Painting(stage, view: stage.view ?? reel.fittingView(), paper: paper ?? StageRoom.paper(for: stage.kind), theme, painters + [PlainPainter()])
        let ground = painting.ground(still)
        let finished = Dictionary(uniqueKeysWithValues: still.figures.map { ($0.id, painting.found($0) + painting.marks($0)) })
        let deeds = Deeds(reel, painting)
        let names = NameSheet(reel, painting, ink: finished, axes: ground, deeds: deeds)
        (self.reel, self.painting, self.finished, self.names) = (reel, painting, finished, names)
        self.ground = (stage.hasAxes ? ground.filter { !$0.isWords } : []) + deeds.lines
        problems = reel.problems + still.figures.compactMap { figure in painting.problem(figure).map { StageProblem(id: figure.id, reason: $0) } }
        play = Later { NamePlay(reel, painting, names, ink: finished) }
        let layers = Dictionary(uniqueKeysWithValues: still.figures.map { ($0.id, $0.form.layer) })
        drawn = (0 ... StageForm.lastLayer).flatMap { layer in stage.things.map(\.id).filter { layers[$0] == layer } }
        firstMover = drawn.firstIndex(where: reel.movers.contains) ?? drawn.count
    }

    /// What cannot be read, worked out or drawn, without drawing the rest.
    public static func problems(on stage: Stage, painters: (Reel) -> [any StagePainter]) -> [StageProblem] {
        let reel = Reel(stage)
        let painting = Painting(stage, view: stage.view ?? reel.fittingView(), paper: StageRoom.paper(for: stage.kind), .light, painters(reel))
        return reel.problems + reel.still.figures.compactMap { figure in painting.problem(figure).map { StageProblem(id: figure.id, reason: $0) } }
    }

    // MARK: - What to draw

    /// The finished picture, thing by thing, so that each can be inked in as it arrives. Names come last, on top of all lines.
    public var still: [InkGroup] {
        let hasAxes = reel.stage.hasAxes
        // Axes that come later are inked in like anything else that is new, and for that they must not have been there without ink.
        return (hasAxes || !ground.isEmpty ? [InkGroup(id: "@ground", marks: ground)] : []) + drawn.compactMap { id in finished[id].map { InkGroup(id: id, marks: $0) } }
            + [InkGroup(id: "@halos", marks: names.halos)] + (hasAxes || !names.axisNumbers.isEmpty ? [InkGroup(id: "@numbers", marks: names.axisNumbers)] : [])
            + names.tags.map { InkGroup(id: "@name " + $0.id, marks: names.marks[$0.id] ?? []) }
    }

    /// Everything at one moment, in order. For films and single pictures.
    public func marks(at time: Double) -> [InkMark] { under + traces.map { $0.faded(traceStrength(at: time)) } + moving(at: time) }

    /// Everything below the first thing that moves.
    public var under: [InkMark] { ground + drawn[..<firstMover].flatMap { finished[$0] ?? [] } }

    /// The finished picture of all that moves, faintly, so it is always clear where things are going.
    public var traces: [InkMark] {
        // A second grid would only be in the way.
        let going = reel.still.figures.filter { reel.movers.contains($0.id) && !$0.isGrid && !hidesTrace($0) }
        return going.flatMap { finished[$0.id] ?? [] }.map { $0.faded(Self.trace) }
    }

    private func hidesTrace(_ figure: Figure) -> Bool {
        reel.beats.contains { beat in beat.targets.contains(figure.id) && painting.hidesTrace(figure, during: beat.step.motion) }
    }

    public func traceStrength(at time: Double) -> Double { max(0, min(1, (length - time) / Self.leaving)) }

    /// Everything from the first thing that moves upward, and all the names, at one moment. In the order of the finished picture, or something
    /// would come to the front when that takes over.
    public func moving(at time: Double) -> [InkMark] {
        let known = Dictionary(uniqueKeysWithValues: reel.frame(at: time).figures.map { ($0.id, $0) })
        let lines = drawn[firstMover...].flatMap { id -> [InkMark] in
            guard let figure = known[id], figure.presence > 0 else { return [] }
            guard reel.movers.contains(id) else { return finished[id] ?? [] }
            return (painting.found(figure) + painting.marks(figure)).map { $0.faded(figure.presence) }
        }
        let named = names.marks(at: time, known, play.value, arrived: 1 - traceStrength(at: time), reel, painting)
        return lines + named.halos + names.axisNumbers + named.words
    }

    /// Works out ahead of time what the first frame of a play would have to wait for. On any thread.
    public func getReady() { if length > 0 { _ = play.value } }

    /// Where a caption may stand, in the strip under the picture. The last `NamePlan.controls` points of that strip are for buttons.
    public var captionFrame: CGRect { names.plan.captionFrame }

    /// The highlighter behind what the voice points at. It goes on `under`, and is nothing for a thing without ink.
    public func highlight(_ id: String, at time: Double = .infinity) -> [InkMark] {
        guard let figure = reel.frame(at: time).figure(id) else { return [] }
        return inked(figure).map { $0.highlighted(brush.theme.accent) }
    }

    /// Its lines and fills without its name, and without what a matrix left behind.
    func inked(_ figure: Figure) -> [InkMark] { painting.marks(figure) }

    /// The plot that a figure is on.
    func brush(of figure: Figure) -> Brush { painting.brush(of: figure) }

    /// Where the name or the number of the finished picture is.
    func frame(ofName figure: Figure) -> CGRect? { names.plan.frames[figure.id] }
}

extension Painting {
    init(_ stage: Stage, view: StageView, paper: CGSize, _ theme: CanvasTheme, _ painters: [any StagePainter]) {
        let room = StageRoom(stage, view: view, paper: paper)
        self.painters = painters
        brush = Brush(room: room, theme: theme, xName: view.below == nil ? stage.xName : "", yName: stage.yName)
        lower = view.below.map { _ in Brush(room: StageRoom(stage, view: view, paper: paper, isBelow: true), theme: theme, xName: stage.xName, yName: "") }
    }
}

extension Figure {
    var isGrid: Bool { if case .grid = form { return true } else { return false } }
}

private extension StageForm {
    static let lastLayer = 5

    /// What covers much lies under what is thin, or a wash would dull the points that everything is about.
    var layer: Int {
        switch self {
        case .grid: return 0
        case .area, .bars: return 1
        case .polygon, .blob, .oval, .outline(_, true), .field: return 2
        case .stamp: return 3
        case let .graph(graph): return graph.isCounted ? 5 : 4
        case let .trail(trail): return trail.isCounted ? 5 : 4
        case .arrow, .line, .path, .outline(_, false), .angle, .contour, .span: return 4
        case .dot, .text, .number: return 5
        }
    }
}

/// Something that takes a while and that most never ask for. Made once, on whichever thread asks first.
final class Later<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private let make: @Sendable () -> Value
    private var known: Value?

    init(_ make: @escaping @Sendable () -> Value) { self.make = make }

    var value: Value {
        lock.withLock {
            if let known { return known }
            let value = make()
            known = value
            return value
        }
    }
}
