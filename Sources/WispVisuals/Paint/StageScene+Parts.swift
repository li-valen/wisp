import CoreGraphics
import WispCanvas

/// What somebody means who draws a circle on a stage while asking. The same as `LaidOutSheet.parts` for other boards.
public extension StageScene {
    /// Close enough together on a line that no loop fits between two of them.
    private static let step = 2

    /// Everything with a place on the paper, in the order of its arrival. A play is over once somebody asks, so this is the finished picture.
    var parts: [BoardPart] {
        reel.still.figures.compactMap { figure in
            let (ink, name) = (inked(figure), frame(ofName: figure))
            let middles = middles(of: figure, ink, name)
            guard !middles.isEmpty else { return nil }
            let frame = ink.map(\.bounds).filter { !$0.isNull }.reduce(name ?? .null) { $0.union($1) }
            return frame.isNull ? nil : BoardPart(
                thing: figure.id, Self.words(for: figure), called: figure.label, frame: frame, spot: figure.form.isEverywhere ? name : nil, middles: middles
            )
        }
    }

    /// A place on the paper in the numbers of the stage: "x from 0.8 to 1.4, y from 2 to 3". A curve is long, and this says which piece of it.
    func words(forArea area: CGRect) -> String {
        let room = lower.flatMap { area.midY > $0.room.area.minY ? $0.room : nil } ?? room
        let (low, high) = (room.spot(CGPoint(x: area.minX, y: area.maxY)), room.spot(CGPoint(x: area.maxX, y: area.minY)))
        func range(_ from: Double, _ to: Double) -> String { "from \(Self.rounded(from, to - from)) to \(Self.rounded(to, to - from))" }
        return "x \(range(low.x, high.x)), y \(range(low.y, high.y))"
    }

    private func middles(of figure: Figure, _ ink: [InkMark], _ name: CGRect?) -> [CGPoint] {
        let named = name.map { [CGPoint(x: $0.midX, y: $0.midY)] } ?? []
        switch figure.form {
        case .line, .path, .graph, .trail, .contour, .span, .outline(_, false):
            return named + ink.flatMap(\.course).enumerated().filter { $0.offset.isMultiple(of: Self.step) }.map(\.element) + ink.flatMap(\.dots)
        case let .arrow(from, to): return named + brush(of: figure).room.points([to, from.mixed(with: to, by: 0.5)])
        // These are everywhere, so only their name can be meant.
        case .grid, .field, .number: return named
        default:
            let box = ink.map(\.bounds).filter { !$0.isNull }.reduce(CGRect.null) { $0.union($1) }
            return named + (figure.form.place.map { [brush(of: figure).room.point($0)] } ?? (box.isNull ? [] : [CGPoint(x: box.midX, y: box.midY)]))
        }
    }

    private static func words(for figure: Figure) -> String {
        "the \(figure.form.noun) \(figure.id)" + (figure.label.isEmpty || figure.label == figure.id ? "" : " " + ReplySplitter.quoted(figure.label))
    }

    /// With as many digits as mean something in a range of this size.
    private static func rounded(_ value: Double, _ size: Double) -> String {
        let decimals = size > 0 ? max(0, min(6, Int((1 - log10(size)).rounded(.up)))) : 2
        let power = pow(10, Double(decimals))
        return StageNumber.short((value * power).rounded() / power)
    }
}

private extension StageForm {
    /// It is long or lies under all the rest, so the box around it says nothing.
    var isEverywhere: Bool {
        switch self {
        case .line, .path, .graph, .trail, .contour, .span, .arrow, .outline(_, false), .grid, .field: true
        default: false
        }
    }

    /// What it is called when it is talked about.
    var noun: String {
        switch self {
        case .number: return "number"
        case .dot: return "dot"
        case let .graph(graph) where graph.isCounted: return "dots"
        case let .trail(trail) where trail.isCounted: return "dots"
        case .arrow: return "arrow"
        case .line, .span: return "line"
        case .path, .trail, .outline(_, false): return "path"
        case .polygon: return "polygon"
        case .blob, .outline(_, true): return "shape"
        case .oval: return "circle"
        case .angle: return "angle"
        case .graph: return "curve"
        case .contour: return "equation"
        case .field: return "field"
        case .area: return "area"
        case .bars: return "bars"
        case .text: return "words"
        case .grid: return "matrix"
        case let .stamp(name, _, _, _): return name
        }
    }
}
