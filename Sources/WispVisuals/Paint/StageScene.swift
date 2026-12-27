import CoreGraphics
import WispCanvas

/// A stage as ink. It paints what never moves once, and the rest for each frame.
///
///     let scene = StageScene(reel, theme: theme, painters: [PlotPainter(), LinearPainter(), SketchPainter()])
///     scene.still                    // everything, for the still picture, by thing
///     scene.under, scene.over        // two layers that stay as they are during the play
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
    private let plan: LabelPlan
    private let readout: Readout
    /// Where the first and the last mover are among the figures.
    private let span: Range<Int>

    /// `paper` is `StageRoom.paper(for:)` unless a film wants another size.
    public init(_ reel: Reel, paper: CGSize? = nil, theme: CanvasTheme, painters: [any StagePainter]) {
        let still = reel.still
        let room = StageRoom(reel.stage, view: reel.stage.view ?? reel.fittingView(), paper: paper ?? StageRoom.paper(for: reel.stage.kind))
        let brush = Brush(room: room, theme: theme, xName: reel.stage.xName, yName: reel.stage.yName)
        let painters = painters + [PlainPainter()]
        self.reel = reel
        self.brush = brush
        self.painters = painters
        ground = painters.lazy.compactMap { $0.ground(still, brush) }.first ?? []
        // Names stay clear of where things are at the end, and as well as they can of where they come from.
        let moments = [still] + (reel.length > 0 ? [0, reel.length / 2].map(reel.frame) : [])
        let ink = moments.flatMap { frame in frame.figures.filter { frame == still || reel.movers.contains($0.id) } }
            .flatMap { Self.marks($0, painters, brush) }.flatMap(\.course)
        readout = Readout(still.figures, ink: ink, brush)
        let words = Dictionary(still.figures.compactMap { figure in Self.words(figure).map { (figure.id, $0) } }) { first, _ in first }
        self.words = words
        let names = still.figures.compactMap { figure in
            words[figure.id].map { (id: figure.id, size: $0.size, spots: Self.spots(figure, painters, brush), seat: figure.nameSeat) }
        }
        plan = LabelPlan(names.filter { $0.seat == .fixed } + names.filter { $0.seat != .fixed }, ink: ink, taken: [readout.frame], in: room.area)
        let places = reel.stage.things.indices.filter { reel.movers.contains(reel.stage.things[$0].id) }
        span = places.first.map { $0 ..< (places.last ?? $0) + 1 } ?? 0 ..< 0
    }

    // MARK: - What to draw

    /// The finished picture, thing by thing, so that each can be inked in as it arrives.
    public var still: [InkGroup] {
        let frame = reel.still
        return [InkGroup(id: "@ground", marks: ground)] + frame.figures.map { InkGroup(id: $0.id, marks: marks($0) + label($0)) }
            + [InkGroup(id: "@numbers", marks: readout.marks(frame, brush))]
    }

    /// Everything at one moment, in order. For films and single pictures.
    public func marks(at time: Double) -> [InkMark] { under + moving(at: time) + over }

    /// Below everything that moves. The finished picture shows through it faintly, so it is always clear where things are going.
    public var under: [InkMark] {
        let still = reel.still
        let traces = still.figures.filter { reel.movers.contains($0.id) }.flatMap { figure -> [InkMark] in
            guard case .plane = figure.form else { return marks(figure).map { $0.faded(Self.trace) } }
            return []  // a second grid would only be in the way
        }
        return ground + layer(still, reel.stage.things[..<span.lowerBound]) + traces
    }

    /// On top of everything that moves.
    public var over: [InkMark] { span.isEmpty ? layer(reel.still, reel.stage.things[...]) + readout.marks(reel.still, brush) : layer(reel.still, reel.stage.things[span.upperBound...]) }

    /// Everything from the first thing that moves to the last one, and the numbers, at one moment.
    public func moving(at time: Double) -> [InkMark] {
        guard !span.isEmpty else { return [] }
        let frame = reel.frame(at: time)
        return layer(frame, reel.stage.things[span]) + readout.marks(frame, brush)
    }

    private func layer(_ frame: StageFrame, _ things: ArraySlice<Thing>) -> [InkMark] {
        let figures = Dictionary(frame.figures.map { ($0.id, $0) }) { first, _ in first }
        let shown = things.compactMap { figures[$0.id] }.filter { $0.presence > 0 }
        // Names last, or a line that comes later would run through them.
        return shown.flatMap { figure in marks(figure).map { $0.faded(figure.presence) } } + shown.flatMap(label)
    }

    /// The highlighter behind what the voice points at. It goes on `under`, and is nothing for a thing without ink.
    public func highlight(_ id: String, at time: Double = .infinity) -> [InkMark] {
        guard let figure = reel.frame(at: time).figure(id) else { return [] }
        return Self.marks(figure, painters, brush).map { $0.highlighted(brush.theme.accent) }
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

    private static func words(_ figure: Figure) -> InkWords? {
        if case .number = figure.form { return nil }
        guard !figure.label.isEmpty else { return nil }
        return InkWords(StageLabel.text(figure.label), .label, width: figure.isText ? 260 : 200, isCentered: figure.isText)
    }

    private func label(_ figure: Figure) -> [InkMark] {
        guard let words = words[figure.id], let seat = plan.seats[figure.id] else { return [] }
        let spots = Self.spots(figure, painters, brush)
        guard spots.indices.contains(seat.spot), brush.room.reach.contains(spots[seat.spot]) else { return [] }
        let frame = LabelPlan.frame(spots[seat.spot], seat.way, words.size)
        // A name comes with the end of its line, not before there is anything to name.
        let presence = figure.presence * max(0, min(1, figure.reach * 4 - 3))
        return [.words(words, at: frame.origin, brush.ink(figure)).faded(presence)]
    }
}

extension Figure {
    var isText: Bool { if case .text = form { return true } else { return false } }

    var nameSeat: LabelPlan.Kind {
        switch form {
        case .text: return .fixed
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

/// The numbers of a stage that have a name, one under the other in the emptiest corner: "h = 0.10". The corner and the room for each are
/// chosen for the finished picture, so nothing moves while the digits run.
struct Readout: Sendable {
    private static let pad: CGFloat = 7
    private static let blank: CGFloat = 5

    private struct Row: Sendable {
        let id: String
        let name: InkWords
        let origin: CGPoint
    }

    let frame: CGRect
    private let rows: [Row]

    init(_ figures: [Figure], ink: [CGPoint], _ brush: Brush) {
        let numbers = figures.compactMap { figure -> (id: String, name: InkWords, width: CGFloat)? in
            guard case let .number(value) = figure.form, !figure.label.isEmpty else { return nil }
            let name = InkWords(StageLabel.text(figure.label) + " =", .label)
            // Room for a minus sign and one more digit than now.
            return (figure.id, name, name.size.width + Self.blank + InkWords("\u{2212}0" + StageNumber.text(value, decimals: max(figure.decimals, StageNumber.usualDecimals)), .figure).size.width)
        }
        guard let widest = numbers.map(\.width).max() else {
            (frame, rows) = (.null, [])
            return
        }
        let area = brush.room.area
        let height = numbers.reduce(0) { $0 + $1.name.size.height }
        let size = CGSize(width: widest + Self.pad * 2, height: height + Self.pad * 2)
        let corners = [CGPoint(x: area.maxX - size.width, y: area.minY), area.origin, CGPoint(x: area.maxX - size.width, y: area.maxY - size.height), CGPoint(x: area.minX, y: area.maxY - size.height)]
        let frames = corners.map { CGRect(origin: $0, size: size) }
        let frame = frames.min { first, second in ink.filter(first.contains).count < ink.filter(second.contains).count } ?? frames[0]
        var top = frame.minY + Self.pad
        rows = numbers.map { number in
            defer { top += number.name.size.height }
            return Row(id: number.id, name: number.name, origin: CGPoint(x: frame.minX + Self.pad, y: top))
        }
        self.frame = frame
    }

    func marks(_ stage: StageFrame, _ brush: Brush) -> [InkMark] {
        guard !rows.isEmpty else { return [] }
        let slip = InkMark.fill(CGPath(roundedRect: frame, cornerWidth: 9, cornerHeight: 9, transform: nil), brush.theme.card).faded(0.86)
        return [slip] + rows.flatMap { row -> [InkMark] in
            guard let figure = stage.figure(row.id), case let .number(value) = figure.form else { return [] }
            let words = InkWords(StageNumber.text(value, decimals: figure.decimals), .figure)
            let drop = (row.name.size.height - words.size.height) / 2
            return [
                .words(row.name, at: row.origin, brush.ink(figure)),
                .words(words, at: CGPoint(x: row.origin.x + row.name.size.width + Self.blank, y: row.origin.y + drop), brush.theme.ink),
            ]
        }
    }
}
