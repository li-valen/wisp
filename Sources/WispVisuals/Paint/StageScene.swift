import CoreGraphics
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
    /// The same for where a linear map found something.
    private static let before: CGFloat = 0.36
    /// Seconds at the end in which the traces go, so that the last moment is the finished picture and nothing else.
    private static let leaving = 0.3

    public let reel: Reel
    public let brush: Brush
    public var room: StageRoom { brush.room }
    /// The same for the second plot, if the board has one.
    public let lower: Brush?

    private let painters: [any StagePainter]
    private let ground: [InkMark]
    /// The numbers along the axes. They lie over the curves, and names keep away from them.
    private let axisNumbers: [InkMark]
    private let words: [String: InkWords]
    private let numbers: [String: NumberRow]
    private let plan: NamePlan
    /// Every id in the order they are drawn in: that of their arrival, but moved squares lie under everything, as they do on Wisp's plane,
    /// and the marker of an area lies under all lines.
    private let drawn: [String]
    /// Where the first one that moves is among those.
    private let firstMover: Int
    /// The lines and fills of the finished picture, by thing.
    private let finished: [String: [InkMark]]

    /// `paper` is `StageRoom.paper(for:)` unless a film wants another size.
    public init(_ reel: Reel, paper: CGSize? = nil, theme: CanvasTheme = .light, painters: [any StagePainter]) {
        let (still, stage) = (reel.still, reel.stage)
        let (view, paper) = (stage.view ?? reel.fittingView(), paper ?? StageRoom.paper(for: stage.kind))
        let room = StageRoom(stage, view: view, paper: paper)
        let brush = Brush(room: room, theme: theme, xName: view.below == nil ? stage.xName : "", yName: stage.yName)
        let lower = view.below.map { _ in Brush(room: StageRoom(stage, view: view, paper: paper, isBelow: true), theme: theme, xName: stage.xName, yName: "") }
        /// Everything about a figure is asked of its own plot.
        func own(_ figure: Figure) -> Brush { figure.isBelow ? lower ?? brush : brush }
        let painters = painters + [PlainPainter()]
        let words = Self.known(still.figures, Self.words)
        let numbers = Self.known(still.figures, NumberRow.init)
        (self.reel, self.brush, self.lower, self.painters, self.words, self.numbers) = (reel, brush, lower, painters, words, numbers)
        let finished = Self.known(still.figures) { Self.marks($0, painters, own($0)) }
        let ground = ([brush] + (lower.map { [$0] } ?? [])).flatMap { brush in painters.lazy.compactMap { $0.ground(still, brush) }.first ?? [] }
        (self.ground, axisNumbers) = (ground.filter { !$0.isWords }, ground.filter(\.isWords))
        self.finished = Dictionary(uniqueKeysWithValues: still.figures.map { figure in
            (figure.id, Self.found(figure, painters, own(figure)) + (finished[figure.id] ?? []))
        })
        plan = NamePlan(Self.axisNames(ground, room) + still.figures.map { figure in
            NamePlan.Name(
                id: figure.id, kind: figure.nameKind, size: words[figure.id]?.size ?? numbers[figure.id]?.size,
                spots: Self.spots(figure, painters, own(figure)), places: Self.places(figure, painters, own(figure)), ink: (finished[figure.id] ?? []).flatMap(\.course),
                dots: (finished[figure.id] ?? []).flatMap(\.dots), body: Self.body(of: figure, finished[figure.id] ?? []), area: own(figure).room.area
            )
        }, in: room.page)
        let drawn = (stage.things.filter(\.isMatrix) + stage.things.filter(\.isArea) + stage.things.filter { !$0.isMatrix && !$0.isArea }).map(\.id)
        (self.drawn, firstMover) = (drawn, drawn.firstIndex(where: reel.movers.contains) ?? drawn.count)
    }

    /// The numbers of the axes as names that are there already, and on a plot the axes as lines that no name should lie on.
    private static func axisNames(_ ground: [InkMark], _ room: StageRoom) -> [NamePlan.Name] {
        let lines = room.kind == .plot ? ground.flatMap(\.course) : []
        return [NamePlan.Name(id: "@axes", kind: .fixed, size: nil, spots: [], ink: lines)] + ground.filter(\.isWords).enumerated().map { index, number in
            let frame = number.bounds.insetBy(dx: 3, dy: 3)
            return NamePlan.Name(id: "@number \(index)", kind: .fixed, size: frame.size, spots: [CGPoint(x: frame.midX, y: frame.midY)], ink: [])
        }
    }

    private static func known<Value>(_ figures: [Figure], _ make: (Figure) -> Value?) -> [String: Value] {
        Dictionary(figures.compactMap { figure in make(figure).map { (figure.id, $0) } }) { first, _ in first }
    }

    /// The plot that a figure is on.
    func brush(of figure: Figure) -> Brush { figure.isBelow ? lower ?? brush : brush }

    // MARK: - What to draw

    /// The finished picture, thing by thing, so that each can be inked in as it arrives. Names come last, on top of all lines.
    public var still: [InkGroup] {
        let figures = reel.still.figures
        return [InkGroup(id: "@ground", marks: ground)] + drawn.compactMap { id in finished[id].map { InkGroup(id: id, marks: $0) } }
            + [InkGroup(id: "@slips", marks: axisSlips + figures.flatMap(slip)), InkGroup(id: "@numbers", marks: axisNumbers)] + figures.map { InkGroup(id: "@name " + $0.id, marks: name($0)) }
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
        reel.beats.contains { beat in beat.targets.contains(figure.id) && painters.contains { $0.hidesTrace(figure, during: beat.step.motion) } }
    }

    public func traceStrength(at time: Double) -> Double { max(0, min(1, (length - time) / Self.leaving)) }

    /// Everything from the first thing that moves upward, and all the names, at one moment. In the order of the finished picture, or something
    /// would come to the front when that takes over.
    public func moving(at time: Double) -> [InkMark] {
        let figures = reel.frame(at: time).figures.filter { $0.presence > 0 }
        let known = Self.known(figures) { $0 }
        let lines = drawn[firstMover...].flatMap { id -> [InkMark] in
            guard let figure = known[id] else { return [] }
            guard reel.movers.contains(id) else { return finished[id] ?? [] }
            return (Self.found(figure, painters, brush(of: figure)) + inked(figure)).map { $0.faded(figure.presence) }
        }
        return lines + axisSlips + figures.flatMap(slip) + axisNumbers + figures.flatMap(name)
    }

    /// Where a caption may stand, in the strip under the picture. The last `NamePlan.controls` points of that strip are for buttons.
    public var captionFrame: CGRect { plan.captionFrame }

    /// The highlighter behind what the voice points at. It goes on `under`, and is nothing for a thing without ink.
    public func highlight(_ id: String, at time: Double = .infinity) -> [InkMark] {
        guard let figure = reel.frame(at: time).figure(id) else { return [] }
        return inked(figure).map { $0.highlighted(brush.theme.accent) }
    }

    // MARK: - One figure

    /// Where a matrix found it.
    private static func found(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [InkMark] {
        figure.before.map { marks(figure.showing($0), painters, brush).map { $0.faded(before) } } ?? []
    }

    private static func marks(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [InkMark] {
        painters.lazy.compactMap { $0.marks(figure, brush) }.first ?? []
    }

    private static func spots(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [CGPoint] {
        brush.room.points(painters.lazy.compactMap { $0.labelSpots(figure, brush) }.first ?? figure.form.labelSpots(in: brush.room))
    }

    private static func body(of figure: Figure, _ marks: [InkMark]) -> CGRect? {
        guard case .stamp = figure.form else { return nil }
        let bounds = marks.map(\.bounds).filter { !$0.isNull }.reduce(CGRect.null) { $0.union($1) }
        return bounds.isNull ? nil : bounds
    }

    private static func places(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [CGPoint] {
        // The first painter that says anything about a name decides about it.
        let decides = painters.first { $0.labelPlaces(figure, brush) != nil || $0.labelSpots(figure, brush) != nil }
        return brush.room.points(decides?.labelPlaces(figure, brush) ?? [])
    }

    // MARK: - Its name

    private static func words(_ figure: Figure) -> InkWords? {
        if case .number = figure.form { return nil }
        guard !figure.label.isEmpty else { return nil }
        let isText = figure.nameKind == .fixed
        return InkWords(StageLabel.text(figure.label), .label, width: isText ? StageLabel.textWidth : StageLabel.width, isCentered: isText)
    }

    /// Its lines and fills without its name, and without what a matrix left behind.
    func inked(_ figure: Figure) -> [InkMark] { Self.marks(figure, painters, brush(of: figure)) }

    /// Where the name or the number of the finished picture is.
    func frame(ofName figure: Figure) -> CGRect? {
        if case let .row(frame)? = plan.seats[figure.id] { return frame }
        return frame(of: figure)
    }

    /// Where its name is at this moment. Nil without one, or when its thing has left the paper.
    private func frame(of figure: Figure) -> CGRect? {
        guard let size = words[figure.id]?.size, let seat = plan.seats[figure.id] else { return nil }
        let brush = brush(of: figure), (spots, index, way): ([CGPoint], Int, CGVector)
        switch seat {
        case .row: return nil
        case let .at(place): (spots, index, way) = (Self.places(figure, painters, brush), place, .zero)
        case let .beside(spot, side): (spots, index, way) = (Self.spots(figure, painters, brush), spot, side)
        }
        guard spots.indices.contains(index), brush.room.reach.contains(spots[index]) else { return nil }
        return NamePlan.frame(spots[index], way, size)
    }

    private func name(_ figure: Figure) -> [InkMark] {
        if let row = numbers[figure.id], case let .row(frame)? = plan.seats[figure.id] {
            return row.marks(figure, at: frame.origin, brush).map { $0.faded(figure.presence) }
        }
        guard let words = words[figure.id], let frame = frame(of: figure) else { return [] }
        return [.words(words, at: frame.origin, brush.nameInk(figure)).faded(Self.presence(ofName: figure))]
    }

    /// Paper under the numbers that a line of the finished picture runs through.
    private var axisSlips: [InkMark] {
        axisNumbers.enumerated().filter { plan.crossed.contains("@number \($0.offset)") }.map { .slip($0.element.bounds.insetBy(dx: 1, dy: 4), brush) }
    }

    private func slip(_ figure: Figure) -> [InkMark] {
        if case let .row(frame)? = plan.seats[figure.id] { return frame.minY < room.page.foot.minY - 4 && frame.minY > room.page.besideTitle.maxY ? [.slip(frame, brush)] : [] }
        // Squares run through every name beside a thing. One inside of a shape stands on its color.
        let isOnSquares = room.kind == .grid && figure.nameKind == .beside
        guard plan.crossed.contains(figure.id) || isOnSquares, let frame = frame(of: figure) else { return [] }
        return [.slip(frame.insetBy(dx: -3, dy: 1), brush).faded(Self.presence(ofName: figure))]
    }

    /// A name comes with the end of its line, not before there is anything to name.
    private static func presence(ofName figure: Figure) -> Double { figure.presence * max(0, min(1, figure.reach * 4 - 3)) }
}

private extension Thing {
    var isMatrix: Bool { if case .matrix = shape { return true } else { return false } }
    var isArea: Bool { if case .area = shape { return true } else { return false } }
}

extension Figure {
    var isGrid: Bool { if case .grid = form { return true } else { return false } }

    var nameKind: NamePlan.Name.Kind {
        switch form {
        case .text: return .fixed
        case .number: return .number
        case .polygon, .blob, .area, .outline(_, true): return .inside
        default: return .beside
        }
    }

    func showing(_ form: StageForm) -> Figure {
        Figure(id: id, form: form, before: nil, label: "", tint: tint, isDashed: isDashed, isFaint: isFaint, isBelow: isBelow, reach: reach, presence: presence, decimals: decimals)
    }
}

/// How the names on a stage are written.
public enum StageLabel {
    /// Beside its thing.
    static let width: CGFloat = 200, textWidth: CGFloat = 260

    /// How large a name is on the paper.
    public static func size(_ label: String) -> CGSize {
        guard !label.isEmpty else { return .zero }
        let text = text(label)
        return text.contains("$") ? InkWords(text, .label, width: width).size : CanvasTheme.measure(text, .note, width)
    }

    /// What can only be math is set as math, also without dollar signs: `u`, `e1`, `v'`, `x^2`, `\sin x`.
    static func text(_ label: String) -> String {
        if label.contains("$") { return label }
        if label.contains(where: { "\\^_".contains($0) }) { return hasWords(label) ? label : "$\(label)$" }
        let letters = label.prefix { $0.isASCII && $0.isLetter }
        let rest = label.dropFirst(letters.count)
        guard letters.count == 1, rest.count <= 2, rest.allSatisfy({ $0.isASCII && $0.isNumber }) || rest.allSatisfy({ $0 == "'" }) else { return label }
        return rest.isEmpty || rest.first == "'" ? "$\(label)$" : "$\(letters)_{\(rest)}$"
    }

    /// Whether there are ordinary words in it, apart from commands such as `\sin`.
    private static func hasWords(_ label: String) -> Bool {
        label.replacing(#/\\[A-Za-z]+/#, with: " ").split { !$0.isLetter }.contains { $0.count > 2 }
    }
}
