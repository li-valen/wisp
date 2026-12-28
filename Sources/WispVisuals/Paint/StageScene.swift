import CoreGraphics
import WispCanvas

/// A stage as ink. It paints what never moves once, and the rest for each frame.
///
///     let scene = StageScene(reel, painters: [PlotPainter(), LinearPainter(), SketchPainter()])
///     scene.still                    // everything, for the still picture, by thing
///     scene.under, scene.over        // two layers that stay as they are during the play. Keep them, they are made anew each time
///     scene.moving(at: time)         // what goes between them, 60 times a second
public struct StageScene: Sendable {
    /// How strongly the finished picture shows through while something is still on its way to it.
    private static let trace: CGFloat = 0.2
    /// The same for where a linear map found something.
    private static let before: CGFloat = 0.36

    public let reel: Reel
    public let brush: Brush
    public var room: StageRoom { brush.room }

    private let painters: [any StagePainter]
    private let ground: [InkMark]
    private let words: [String: InkWords]
    private let numbers: [String: NumberRow]
    private let plan: NamePlan
    /// Where the first and the last mover are among the things.
    private let span: Range<Int>

    /// `paper` is `StageRoom.paper(for:)` unless a film wants another size.
    public init(_ reel: Reel, paper: CGSize? = nil, theme: CanvasTheme = .light, painters: [any StagePainter]) {
        let (still, stage) = (reel.still, reel.stage)
        let room = StageRoom(stage, view: stage.view ?? reel.fittingView(), paper: paper ?? StageRoom.paper(for: stage.kind))
        let brush = Brush(room: room, theme: theme, xName: stage.xName, yName: stage.yName)
        let painters = painters + [PlainPainter()]
        let words = Self.known(still.figures, Self.words)
        let numbers = Self.known(still.figures, NumberRow.init)
        (self.reel, self.brush, self.painters, self.words, self.numbers) = (reel, brush, painters, words, numbers)
        ground = painters.lazy.compactMap { $0.ground(still, brush) }.first ?? []
        plan = NamePlan(still.figures.map { figure in
            NamePlan.Name(
                id: figure.id, kind: figure.nameKind, size: words[figure.id]?.size ?? numbers[figure.id]?.size,
                spots: Self.spots(figure, painters, brush), ink: Self.marks(figure, painters, brush).flatMap(\.course)
            )
        }, in: room.page)
        let places = stage.things.indices.filter { reel.movers.contains(stage.things[$0].id) }
        span = places.first.map { $0 ..< (places.last ?? $0) + 1 } ?? 0 ..< 0
    }

    private static func known<Value>(_ figures: [Figure], _ make: (Figure) -> Value?) -> [String: Value] {
        Dictionary(figures.compactMap { figure in make(figure).map { (figure.id, $0) } }) { first, _ in first }
    }

    // MARK: - What to draw

    /// The finished picture, thing by thing, so that each can be inked in as it arrives. Names come last, on top of all lines.
    public var still: [InkGroup] {
        let figures = reel.still.figures
        return [InkGroup(id: "@ground", marks: ground)] + figures.map { InkGroup(id: $0.id, marks: marks($0)) }
            + [InkGroup(id: "@slips", marks: figures.flatMap(slip))] + figures.map { InkGroup(id: "@name " + $0.id, marks: name($0)) }
    }

    /// Everything at one moment, in order. For films and single pictures.
    public func marks(at time: Double) -> [InkMark] { under + moving(at: time) + over }

    /// Below everything that moves. The finished picture shows through it faintly, so it is always clear where things are going.
    public var under: [InkMark] {
        let still = reel.still
        let traces = still.figures.filter { reel.movers.contains($0.id) }.flatMap { figure -> [InkMark] in
            guard case .grid = figure.form else { return marks(figure).map { $0.faded(Self.trace) } }
            return []  // a second grid would only be in the way
        }
        return ground + layer(still, reel.stage.things[..<span.lowerBound]) + traces
    }

    /// On top of everything that moves.
    public var over: [InkMark] { layer(reel.still, reel.stage.things[span.upperBound...]) }

    /// Everything from the first thing that moves to the last one, at one moment.
    public func moving(at time: Double) -> [InkMark] { span.isEmpty ? [] : layer(reel.frame(at: time), reel.stage.things[span]) }

    /// Where a caption may stand, in the strip under the picture. The last `NamePlan.controls` points of that strip are for buttons.
    public var captionFrame: CGRect { plan.captionFrame }

    /// The highlighter behind what the voice points at. It goes on `under`, and is nothing for a thing without ink.
    public func highlight(_ id: String, at time: Double = .infinity) -> [InkMark] {
        guard let figure = reel.frame(at: time).figure(id) else { return [] }
        return Self.marks(figure, painters, brush).map { $0.highlighted(brush.theme.accent) }
    }

    private func layer(_ frame: StageFrame, _ things: ArraySlice<Thing>) -> [InkMark] {
        let figures = Self.known(frame.figures) { $0 }
        let shown = things.compactMap { figures[$0.id] }.filter { $0.presence > 0 }
        return shown.flatMap { figure in marks(figure).map { $0.faded(figure.presence) } } + shown.flatMap(slip) + shown.flatMap(name)
    }

    // MARK: - One figure

    private func marks(_ figure: Figure) -> [InkMark] {
        let found = figure.before.map { Self.marks(figure.showing($0), painters, brush).map { $0.faded(Self.before) } } ?? []
        return found + Self.marks(figure, painters, brush)
    }

    private static func marks(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [InkMark] {
        painters.lazy.compactMap { $0.marks(figure, brush) }.first ?? []
    }

    private static func spots(_ figure: Figure, _ painters: [any StagePainter], _ brush: Brush) -> [CGPoint] {
        brush.room.points(painters.lazy.compactMap { $0.labelSpots(figure, brush) }.first ?? figure.form.labelSpots(in: brush.room))
    }

    // MARK: - Its name

    private static func words(_ figure: Figure) -> InkWords? {
        if case .number = figure.form { return nil }
        guard !figure.label.isEmpty else { return nil }
        let isText = figure.nameKind == .fixed
        return InkWords(StageLabel.text(figure.label), .label, width: isText ? 260 : 200, isCentered: isText)
    }

    /// Its lines and fills without its name, and without what a matrix left behind.
    func inked(_ figure: Figure) -> [InkMark] { Self.marks(figure, painters, brush) }

    /// Where the name or the number of the finished picture is.
    func frame(ofName figure: Figure) -> CGRect? {
        if case let .row(frame)? = plan.seats[figure.id] { return frame }
        return frame(of: figure)
    }

    /// Where its name is at this moment. Nil without one, or when its thing has left the paper.
    private func frame(of figure: Figure) -> CGRect? {
        guard let size = words[figure.id]?.size, case let .beside(spot, way)? = plan.seats[figure.id] else { return nil }
        let spots = Self.spots(figure, painters, brush)
        guard spots.indices.contains(spot), room.reach.contains(spots[spot]) else { return nil }
        return NamePlan.frame(spots[spot], way, size)
    }

    private func name(_ figure: Figure) -> [InkMark] {
        if let row = numbers[figure.id], case let .row(frame)? = plan.seats[figure.id] {
            return row.marks(figure, at: frame.origin, brush).map { $0.faded(figure.presence) }
        }
        guard let words = words[figure.id], let frame = frame(of: figure) else { return [] }
        return [.words(words, at: frame.origin, brush.ink(figure)).faded(Self.presence(ofName: figure))]
    }

    private func slip(_ figure: Figure) -> [InkMark] {
        if case let .row(frame)? = plan.seats[figure.id] { return frame.minY < room.page.foot.minY - 4 ? [.slip(frame, brush)] : [] }
        guard plan.crossed.contains(figure.id), let frame = frame(of: figure) else { return [] }
        return [.slip(frame.insetBy(dx: -3, dy: 1), brush).faded(Self.presence(ofName: figure))]
    }

    /// A name comes with the end of its line, not before there is anything to name.
    private static func presence(ofName figure: Figure) -> Double { figure.presence * max(0, min(1, figure.reach * 4 - 3)) }
}

extension Figure {
    var nameKind: NamePlan.Name.Kind {
        switch form {
        case .text: return .fixed
        case .number: return .number
        case .polygon, .blob, .area, .outline(_, true): return .inside
        default: return .beside
        }
    }

    func showing(_ form: StageForm) -> Figure {
        Figure(id: id, form: form, before: nil, label: "", tint: tint, isDashed: isDashed, isFaint: isFaint, reach: reach, presence: presence, decimals: decimals)
    }
}

/// How the names on a stage are written.
enum StageLabel {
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
