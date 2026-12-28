import CoreGraphics
import WispCanvas

/// Where the names and the numbers of a stage stand.
///
/// They are placed one after the other, in the order in which their things arrived, and each one only looks at what was there
/// before it. So nothing that comes later can move a name, no matter what it is. During a play a name travels with its thing, on the same
/// side of it.
struct NamePlan: Sendable {
    enum Seat: Equatable, Sendable {
        /// The number of its place among `labelPlaces`.
        case at(place: Int)
        /// The number of the spot among `labelSpots`, and the way from there to the middle of the name, in points.
        case beside(spot: Int, way: CGVector)
        /// A number in the strip under the picture.
        case row(CGRect)
    }

    struct Name {
        enum Kind {
            /// Words that stand on their own are where they were put.
            case fixed
            /// In the middle of a shape if there is room, and next to it if not.
            case inside
            case beside
            /// A number, which has no place of its own.
            case number
        }

        let id: String
        let kind: Kind
        /// Nil for a thing without a name, whose ink still counts.
        let size: CGSize?
        let spots: [CGPoint]
        /// Where its middle may be. These come before the spots.
        var places: [CGPoint] = []
        /// Where the lines of the thing run.
        let ink: [CGPoint]
        /// Names keep away from them too, but no slip of paper may ever hide one.
        var dots: [CGPoint] = []
        /// A drawing that no other name should lie on.
        var body: CGRect?
        /// The plot it belongs to, if there are two.
        var area: CGRect?
    }

    private static let gap: CGFloat = 8
    private static let rowGap: CGFloat = 8
    /// The right end of the strip belongs to the button and the controls of the player.
    static let controls: CGFloat = 150
    private static let mostSpots = 6
    private static let sides: [CGVector] = [
        CGVector(dx: 1, dy: -1), CGVector(dx: -1, dy: -1), CGVector(dx: 1, dy: 1), CGVector(dx: -1, dy: 1),
        CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1),
    ]

    private(set) var seats: [String: Seat] = [:]
    /// The names that a later line runs through. They get a slip of paper under them.
    private(set) var crossed: Set<String> = []

    private var frames: [(id: String, frame: CGRect)] = []
    private var ink: [CGPoint] = []
    private var bodies: [CGRect] = []
    private var rows: [CGRect] = []
    /// The part of the title's line that is still free.
    private var besideTitle: CGRect
    private let area: CGRect
    private let foot: CGRect

    init(_ names: [Name], in page: InkPage) {
        (area, foot, besideTitle) = (page.area, page.foot, page.besideTitle)
        for name in names {
            let through = frames.filter { item in name.ink.contains { item.frame.insetBy(dx: 1, dy: 2).contains($0) } }
            crossed.formUnion(through.map(\.id))
            ink += name.ink + name.dots
            if let size = name.size {
                if name.kind == .number { addRow(name.id, size) } else { seat(name, size) }
            }
            bodies += name.body.map { [$0] } ?? []
        }
    }

    static func frame(_ spot: CGPoint, _ way: CGVector, _ size: CGSize) -> CGRect {
        CGRect(x: spot.x + way.dx - size.width / 2, y: spot.y + way.dy - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - Names

    private mutating func seat(_ name: Name, _ size: CGSize) {
        let rated = Self.options(for: name, size).enumerated().map { rank, option in
            (option.seat, option.frame, cost: cost(of: option.frame, in: name.area ?? area) + CGFloat(rank) * 0.35)
        }
        guard let (seat, frame, _) = rated.min(by: { $0.cost < $1.cost }) else { return }
        seats[name.id] = seat
        frames.append((name.id, frame))
    }

    private static func options(for name: Name, _ size: CGSize) -> [(seat: Seat, frame: CGRect)] {
        let exact = name.places.enumerated().filter(\.element.isFinite).map { (Seat.at(place: $0), frame($1, .zero, size)) }
        let middle = name.spots.isEmpty || name.kind == .beside ? [] : [(spot: 0, way: CGVector.zero)]
        let beside = middle + (name.kind == .fixed ? [] : around(name.spots, size))
        return exact + beside.map { (.beside(spot: $0.spot, way: $0.way), frame(name.spots[$0.spot], $0.way, size)) }
    }

    private static func around(_ spots: [CGPoint], _ size: CGSize) -> [(spot: Int, way: CGVector)] {
        spots.prefix(mostSpots).indices.filter { spots[$0].isFinite }.flatMap { spot in
            sides.map { side in
                let isCorner = side.dx != 0 && side.dy != 0
                let (across, up) = isCorner ? (gap * 0.6, gap * 0.3) : (gap, gap * 0.6)
                return (spot, CGVector(dx: side.dx * (size.width / 2 + across), dy: side.dy * (size.height / 2 + up)))
            }
        }
    }

    private func cost(of frame: CGRect, in area: CGRect) -> CGFloat {
        func size(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
        let covered = frames.reduce(0) { $0 + size($1.frame.insetBy(dx: -4, dy: -2).intersection(frame)) }
        let outside = size(frame) - size(frame.intersection(area.insetBy(dx: -8, dy: -8)))
        return covered * 2 + outside * 4 + crossings(frame) * 2 + bodies.reduce(0) { $0 + size($1.intersection(frame)) }
    }

    private func crossings(_ frame: CGRect) -> CGFloat {
        let inner = frame.insetBy(dx: -4, dy: -1)
        return ink.reduce(0) { $0 + (inner.contains($1) ? 1 : 0) }
    }

    // MARK: - Numbers

    /// In the strip under the picture, from left to right, where nothing else is. What does not fit there stands to the right of the title, and only
    /// after that in a row over the picture.
    private mutating func addRow(_ id: String, _ size: CGSize) {
        let last = rows.last ?? CGRect(x: foot.minX - Self.rowGap, y: foot.midY - size.height / 2, width: 0, height: size.height)
        let isFull = last.maxX + Self.rowGap + size.width > foot.maxX - Self.controls
        if isFull, size.width <= besideTitle.width {
            let frame = CGRect(x: besideTitle.maxX - size.width, y: besideTitle.midY - size.height / 2, width: size.width, height: size.height)
            besideTitle.size.width -= size.width + Self.rowGap
            frames.append((id, frame))
            return seats[id] = .row(frame)
        }
        let frame = isFull
            ? CGRect(origin: CGPoint(x: foot.minX, y: last.minY - size.height - 2), size: size)
            : CGRect(origin: CGPoint(x: last.maxX + Self.rowGap, y: last.midY - size.height / 2), size: size)
        rows.append(frame)
        frames.append((id, frame))
        seats[id] = .row(frame)
    }

    /// What is left of the strip between the numbers and the controls, for a caption.
    var captionFrame: CGRect {
        let start = (rows.filter { $0.intersects(foot) }.map(\.maxX).max() ?? foot.minX - Self.rowGap) + Self.rowGap
        return CGRect(x: start, y: foot.minY, width: max(0, foot.maxX - Self.controls - start), height: foot.height)
    }
}

private extension CGPoint {
    var isFinite: Bool { x.isFinite && y.isFinite }
}

/// A number of the stage with its name, "h = 0.10".
struct NumberRow: Sendable {
    private static let blank: CGFloat = 5
    private static let pad = CGSize(width: 7, height: 2)

    private let name: InkWords
    /// With room for a minus sign and one more digit than the number has now, so that running digits never leave it.
    let size: CGSize

    /// Nil for what is no number or has no name.
    init?(_ figure: Figure) {
        guard case let .number(value) = figure.form, !figure.label.isEmpty else { return nil }
        name = InkWords(StageLabel.text(figure.label) + " =")
        let digits = InkWords("\u{2212}0" + StageNumber.text(value, decimals: max(figure.decimals, StageNumber.usualDecimals)), .figure).size
        size = CGSize(width: name.size.width + Self.blank + digits.width + Self.pad.width * 2, height: max(name.size.height, digits.height) + Self.pad.height * 2)
    }

    func marks(_ figure: Figure, at corner: CGPoint, _ brush: Brush) -> [InkMark] {
        guard case let .number(value) = figure.form else { return [] }
        let words = InkWords(StageNumber.text(value, decimals: figure.decimals), .figure)
        let top = corner.y + (size.height - name.size.height) / 2
        return [
            .words(name, at: CGPoint(x: corner.x + Self.pad.width, y: top), brush.ink(figure)),
            .words(words, at: CGPoint(x: corner.x + Self.pad.width + name.size.width + Self.blank, y: top + (name.size.height - words.size.height) / 2), brush.theme.ink),
        ]
    }
}

extension InkMark {
    /// A bit of paper under words that a line runs through.
    static func slip(_ frame: CGRect, _ brush: Brush) -> InkMark {
        let corner = min(8, frame.height / 2)
        return .fill(CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil), brush.theme.paper).faded(0.82)
    }
}
