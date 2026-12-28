import CoreGraphics
import simd
import WispCanvas
import WispVisuals

/// A name in space, on one side of what it names. It never moves, unless space is turned as a whole.
struct SpaceLabel: Sendable {
    enum Host: Equatable, Sendable {
        /// The end of an axis.
        case axis(Place3)
        /// A place before the matrix, or in a picture without one.
        case start(Place3)
        /// A place on what is only there at the end. The name comes in where it stays.
        case end(Place3)
    }

    enum Tone: Equatable, Sendable { case soft, ink, line, marker(Int) }

    let words: InkWords
    let host: Host
    /// From the place to the middle of the words, in points.
    let way: CGVector
    let tone: Tone
}

/// Finds a side for every name, one after the other, each clear of the lines and of the names before it.
struct SpaceLabelPlan {
    private struct Wish {
        let words: InkWords
        let host: SpaceLabel.Host
        /// Where it is at the end.
        let place: Place3
        let tone: SpaceLabel.Tone
    }

    private static let gap: CGFloat = 7

    let camera: SpaceCamera
    let unit: Double
    /// All that the drawing has, as the camera sees it.
    let paper: CGRect

    func labels(
        _ word: SpaceWord, tips: [Place3], ends: [Place3], image: SpaceDrawing.Flat?, kernel: SpaceDrawing.Flat?, hinge: SpaceDrawing.Flat?, others: [SpaceDrawing.Flat],
        hasCube: Bool, floor: (x: ClosedRange<Double>, y: ClosedRange<Double>), axes: Place3
    ) -> [SpaceLabel] {
        let columns = hasCube ? word.map?.columns.map { $0 / unit } ?? [] : []
        let axisEnds = [Place3(axes.x, 0, 0), Place3(0, axes.y, 0), Place3(0, 0, axes.z)]
        let flats: [SpaceDrawing.Flat] = others + [image, kernel, hinge].compactMap { $0 }
        let arrows: [Place3] = tips + ends
        // The dotted lines from a tip, down to its shadow or to where the matrix takes it.
        let ways: [Edge] = zip(tips, word.map == nil ? tips.map { Place3($0.x, $0.y, 0) } : ends).map { ($0, $1) }
        let ink: [CGPoint] = arrows.flatMap { dots(.zero, $0) } + ways.flatMap { dots($0.from, $0.to) }
        let lines: [CGPoint] = (columns + axisEnds).flatMap { dots(.zero, $0) }
        let thin: [CGPoint] = (flats.flatMap { Self.border($0.corners) } + Self.cubeEdges(columns)).flatMap { dots($0.from, $0.to) }
        let wishes = names(word, tips, ends) + flatNames(image, kernel, hinge, awayFrom: tips + ends) + axisNames(axisEnds) + scaleNames(floor)
        return wishes.reduce(into: (labels: [SpaceLabel](), frames: [CGRect]())) { result, wish in
            let (way, frame) = seat(wish, clearOf: [(ink, 70), (lines, 16), (thin, 5)], result.frames)
            result.labels.append(SpaceLabel(words: wish.words, host: wish.host, way: way, tone: wish.tone))
            result.frames.append(frame)
        }.labels
    }

    private func dots(_ from: Place3, _ to: Place3) -> [CGPoint] { (0 ... 30).map { camera.point(from + (to - from) * Double($0) / 30) } }

    private typealias Edge = (from: Place3, to: Place3)

    private static func border(_ corners: [Place3]) -> [Edge] { corners.indices.map { (corners[$0], corners[($0 + 1) % corners.count]) } }

    private static func cubeEdges(_ sides: [Place3]) -> [Edge] {
        guard sides.count == 3 else { return [] }
        return (0 ..< 3).flatMap { index -> [Edge] in
            let (next, last) = (sides[(index + 1) % 3], sides[(index + 2) % 3])
            return [Place3.zero, next, last, next + last].map { ($0, $0 + sides[index]) }
        }
    }

    /// `ink` is what lies there, with how bad it is to stand on a point of it. A vector through a number makes it another number.
    private func seat(_ wish: Wish, clearOf ink: [(points: [CGPoint], cost: CGFloat)], _ frames: [CGRect]) -> (CGVector, CGRect) {
        let (spot, size) = (camera.point(wish.place), wish.words.size)
        let away = CGVector(dx: spot.x - camera.origin.x, dy: spot.y - camera.origin.y)
        let options = Self.sides(size, away).enumerated().map { rank, way -> (way: CGVector, frame: CGRect, cost: CGFloat) in
            let frame = CGRect(x: spot.x + way.dx - size.width / 2, y: spot.y + way.dy - size.height / 2, width: size.width, height: size.height)
            let covered = frames.map { $0.insetBy(dx: -4, dy: -1).intersection(frame) }.reduce(0) { $0 + ($1.isNull ? 0 : $1.width * $1.height) }
            let inner = frame.insetBy(dx: -3, dy: 1)
            let crossed = ink.reduce(0) { $0 + CGFloat($1.points.filter(inner.contains).count) * $1.cost }
            let inside = frame.intersection(paper), outside = size.width * size.height - (inside.isNull ? 0 : inside.width * inside.height)
            return (way, frame, covered + crossed + outside * 2 + CGFloat(rank))
        }
        let best = options.min { $0.cost < $1.cost } ?? options[0]
        return (best.way, best.frame)
    }

    /// Around a place, first further out on its own line. Close to it, and then further and further away.
    private static func sides(_ size: CGSize, _ away: CGVector) -> [CGVector] {
        let start = away.dx == 0 && away.dy == 0 ? -CGFloat.pi / 2 : atan2(away.dy, away.dx)
        return [gap, gap * 2.2, gap * 3.4, gap * 4.6].flatMap { gap in
            [0, 1, -1, 2, -2, 3, -3, 4, 5, -5, 6, -6].map { turn -> CGVector in
                let angle = start + CGFloat(turn) * .pi / 6
                let (x, y) = (cos(angle), sin(angle))
                // As far as it takes for the box of the words to leave the place alone.
                let far = min(abs(x) > 0.01 ? (size.width / 2 + gap) / abs(x) : .infinity, abs(y) > 0.01 ? (size.height / 2 + gap * 0.7) / abs(y) : .infinity)
                return CGVector(dx: x * far, dy: y * far)
            }
        }
    }

    // MARK: - What has a name

    private func names(_ word: SpaceWord, _ tips: [Place3], _ ends: [Place3]) -> [Wish] {
        let starts = word.vectors.enumerated().filter { !$0.element.name.isEmpty }.map { index, vector -> Wish in
            Wish(words: InkShelf.words(Self.math(vector.name), .strong), host: .start(tips[index]), place: tips[index], tone: word.map == nil ? .marker(index) : .soft)
        }
        guard word.map != nil else { return starts }
        return word.vectors.indices.filter { simd_length(ends[$0]) > 1e-9 }.map { index in
            Wish(words: InkShelf.words(Self.numbers(ends[index] * unit), .label), host: .end(ends[index]), place: ends[index], tone: .ink)
        } + starts
    }

    private func flatNames(_ image: SpaceDrawing.Flat?, _ kernel: SpaceDrawing.Flat?, _ hinge: SpaceDrawing.Flat?, awayFrom tips: [Place3]) -> [Wish] {
        /// How good a corner of a plane is for its name: far from every tip, or it would look like the name of a vector, and rather on the right and up.
        func worth(_ corner: Place3) -> CGFloat {
            let place = camera.point(corner)
            let near = tips.map(camera.point).map { hypot($0.x - place.x, $0.y - place.y) }.min() ?? .infinity
            return min(near, 90) + place.x * 0.12 - place.y * 0.06
        }
        /// The upper end of a line, and the best corner of a plane.
        func place(_ flat: SpaceDrawing.Flat) -> Place3 {
            switch flat {
            case let .line(end): return end.z < 0 ? -end : end
            case let .axis(end): return end
            case .patch: return flat.corners.max { worth($0) < worth($1) } ?? .zero
            }
        }
        return [image.map { Wish(words: InkShelf.words("image", .label), host: .end(place($0)), place: place($0), tone: .line) },
                kernel.map { Wish(words: InkShelf.words("kernel", .label), host: .start(place($0)), place: place($0), tone: .line) },
                hinge.map { Wish(words: InkShelf.words("axis", .label), host: .axis(place($0)), place: place($0), tone: .line) }].compactMap { $0 }
    }

    private func axisNames(_ ends: [Place3]) -> [Wish] {
        zip(["x", "y", "z"], ends).map { Wish(words: InkShelf.words("$\($0)$", .label), host: .axis($1), place: $1, tone: .soft) }
    }

    /// Where a square is one, nobody needs a number. Otherwise the last line on each axis says how far it is.
    private func scaleNames(_ floor: (x: ClosedRange<Double>, y: ClosedRange<Double>)) -> [Wish] {
        guard unit != 1 else { return [] }
        let ends = [(floor.x.upperBound, Place3(floor.x.upperBound, 0, 0)), (floor.y.upperBound, Place3(0, floor.y.upperBound, 0))]
        return ends.map { Wish(words: InkShelf.words(StageNumber.short(($0.0 * unit * 1000).rounded() / 1000), .tick), host: .axis($0.1), place: $0.1, tone: .soft) }
    }

    /// `u`, `b1` and `v2` as in a book.
    private static func math(_ name: String) -> String {
        let letters = name.prefix { $0.isLetter }, digits = name.dropFirst(letters.count)
        guard letters.count == 1 else { return name }
        return digits.isEmpty ? "$\(letters)$" : "$\(letters)_{\(digits)}$"
    }

    private static func numbers(_ place: Place3) -> String {
        "(" + [place.x, place.y, place.z].map { StageNumber.text(($0 * 100).rounded() / 100, decimals: decimals($0)) }.joined(separator: ", ") + ")"
    }

    /// No more than two, and none that say nothing.
    private static func decimals(_ value: Double) -> Int {
        let hundredths = Int((abs(value) * 100).rounded())
        return hundredths.isMultiple(of: 100) ? 0 : hundredths.isMultiple(of: 10) ? 1 : 2
    }
}
