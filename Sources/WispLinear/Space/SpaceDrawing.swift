import CoreGraphics
import Foundation
import simd
import WispCanvas
import WispVisuals

/// Space seen from above: a floor of squares, three axes, vectors with their shadows, the plane or line that they span, and what a matrix does to
/// all of it, moving from nothing done.
///
/// Everything here goes through the origin. So what lies behind a plane lies behind all of it, and the floor cuts everything in one place.
struct SpaceDrawing: WrittenDrawing {
    struct Pointer: Sendable {
        let name: String
        /// In squares, like everything in the picture.
        let tip: Place3
        let color: Int?
    }

    /// A thing with one or two dimensions through the origin.
    enum Flat: Sendable {
        case line(Place3)
        /// What space turns around. It only sticks out a little on the other side of the origin.
        case axis(Place3)
        case patch(SpacePatch)

        static let stub = 0.35

        /// The upright end of an axis is the one that points up.
        var asAxis: Flat {
            guard case let .line(end) = self else { return self }
            return .axis(end.z < -1e-9 ? -end : end)
        }

        var corners: [Place3] {
            switch self {
            case let .line(end): return [end, -end]
            case let .axis(end): return [end, -end * Self.stub]
            case let .patch(patch): return patch.corners
            }
        }
    }

    private enum Metrics {
        /// Room for names around the drawing, in points.
        static let margin = CGSize(width: 40, height: 22)
        static let mostSquares = 4.5
        static let axis = 0.55
        /// What there is of space at least.
        static let least = Place3(2, 2, 1.4)
    }

    let size: CGSize
    let way: SpaceWay?
    /// The side of the cube that the matrix takes along, which is one in the numbers of the matrix.
    let side: Double
    let vectors: [Pointer]
    let spans: [Flat]
    /// What a matrix leaves, and what it takes to zero. Nil when it keeps all of space.
    let image: Flat?
    let kernel: Flat?
    /// The line that space turns around, if it does.
    let hinge: Flat?
    /// The matrix lets every vector fall onto a plane or a line and leaves what is there. Then all that counts are the vectors and where they land.
    let isShadow: Bool
    /// They fall straight, so each of them lands on the closest point there is.
    let isStraight: Bool
    let floor: (x: ClosedRange<Double>, y: ClosedRange<Double>)
    let axes: Place3
    let labels: [SpaceLabel]
    private let lookout: Lookout
    private let scale: Double
    /// From the middle of the drawing to the origin.
    private let origin: CGVector

    init(_ word: SpaceWord, in box: CGSize) {
        let numbers = Self.places(word)
        let unit = Self.unit(for: numbers.map { simd_reduce_max(simd_abs($0)) }.max() ?? 1)
        let tips = word.vectors.map { $0.tip / unit }, ends = tips.compactMap { word.map?($0) }
        way = word.map.map(SpaceWay.init)
        side = 1 / unit
        vectors = word.vectors.enumerated().map { Pointer(name: $1.name, tip: tips[$0], color: word.map == nil ? $0 : nil) }
        spans = word.spans.compactMap { numbers in Self.flat(numbers.map { tips[$0] }, holding: tips) }
        image = word.map.flatMap { $0.image.count == 3 ? nil : Self.flat($0.image.map { $0 / unit }, holding: ends + Self.cube($0).map { $0 / unit }) }
        kernel = word.map.flatMap { Self.flat($0.kernel, holding: []) }
        hinge = kernel == nil ? word.map?.turnedAround.flatMap { Self.flat([$0], holding: ends)?.asAxis } : nil
        isShadow = word.map?.isShadow == true && !word.vectors.isEmpty && image != nil
        isStraight = isShadow && word.map?.isEven == true
        let inside = numbers.map { $0 / unit } + [Metrics.least]
        let far = inside.reduce(Place3.zero) { simd_max($0, $1) }, near = inside.reduce(Place3.zero) { simd_min($0, $1) }
        let floor = (x: min(-1, near.x.rounded(.down)) ... far.x.rounded(.up), y: min(-1, near.y.rounded(.down)) ... far.y.rounded(.up))
        axes = Place3(floor.x.upperBound, floor.y.upperBound, far.z) + Place3(repeating: Metrics.axis)
        self.floor = floor
        let flats: [Flat] = spans + [image, kernel, hinge].compactMap { $0 }
        // Where vectors fall onto a plane, the way they fall has to be seen, too.
        lookout = Self.lookout(word, tips + ends + (image == nil ? [] : zip(tips, ends).map { $0 - $1 }), flats)
        // Everything that will ever be seen, so that nothing has to be cut or moved later.
        let ground: [Place3] = [floor.x.lowerBound, floor.x.upperBound].flatMap { x in [floor.y.lowerBound, floor.y.upperBound].map { Place3(x, $0, 0) } }
        let ends3 = [Place3(axes.x, 0, 0), Place3(0, axes.y, 0), Place3(0, 0, axes.z)]
        let all: [Place3] = Array(inside.dropLast()) + ground + flats.flatMap(\.corners) + ends3
        let places = all.map(SpaceCamera(lookout).point)
        let (left, right) = (places.map(\.x).min() ?? 0, places.map(\.x).max() ?? 1)
        let (top, bottom) = (places.map(\.y).min() ?? 0, places.map(\.y).max() ?? 1)
        let scale = max(20, min((box.width - Metrics.margin.width * 2) / (right - left), (box.height - Metrics.margin.height * 2) / (bottom - top)))
        self.scale = Double(scale)
        size = CGSize(width: (right - left) * scale + Metrics.margin.width * 2, height: (bottom - top) * scale + Metrics.margin.height * 2)
        origin = CGVector(dx: -(left + right) / 2 * scale, dy: -(top + bottom) / 2 * scale)
        let paper = CGRect(x: left * scale - Metrics.margin.width, y: top * scale - Metrics.margin.height, width: size.width, height: size.height)
        labels = SpaceLabelPlan(camera: SpaceCamera(lookout, scale: Double(scale)), unit: unit, paper: paper)
            .labels(word, tips: tips, ends: ends, image: image, kernel: kernel, hinge: hinge, others: spans, hasCube: !isShadow, floor: floor, axes: axes)
    }

    /// `turn` is how far it still is from where one looks at it in the end.
    func camera(around middle: CGPoint, turn: Double) -> SpaceCamera { SpaceCamera(lookout, turn: turn, scale: scale, origin: middle + origin) }

    /// How much one square is: 1, 2, 5, 10 and so on, so that a few are enough for the largest number. Less than one when all of them are small.
    private static func unit(for most: Double) -> Double {
        let powers = most > 0.75 ? 0 ... 4 : -3 ... 0
        let steps = powers.lazy.flatMap { power in [1.0, 2, 5].map { $0 * pow(10, Double(power)) } }
        return steps.first { most / $0 <= Metrics.mostSquares } ?? pow(10, 4)
    }

    /// Every place that has to be on the picture, in the numbers of the word.
    private static func places(_ word: SpaceWord) -> [Place3] {
        let tips = word.vectors.map(\.tip)
        guard let map = word.map else { return tips }
        return tips + tips.map { map($0) } + cube(map) + [Place3(1, 1, 1)]
    }

    /// The corners of the cube with side one, after a map.
    private static func cube(_ map: SpaceMap) -> [Place3] {
        (0 ..< 8).map { corner in map(Place3(Double(corner & 1), Double(corner >> 1 & 1), Double(corner >> 2 & 1))) }
    }

    private static func lookout(_ word: SpaceWord, _ tips: [Place3], _ flats: [Flat]) -> Lookout {
        let normals = flats.compactMap { flat -> Place3? in if case let .patch(patch) = flat { return patch.normal } else { return nil } }
        let lines = flats.compactMap { flat -> Place3? in
            switch flat {
            case let .line(end), let .axis(end): return end
            case .patch: return nil
            }
        }
        let columns = word.map.map { $0.image.count == 3 ? $0.columns : [] } ?? []
        let faces = columns.isEmpty ? [] : (0 ..< 3).map { simd_cross(columns[$0], columns[($0 + 1) % 3]) }
        let vectors = tips.filter { simd_length($0) > 1e-6 }
        return .best(planes: normals, vectors: vectors + lines, arrows: vectors + columns + [Place3(0, 0, 1)], faces: faces)
    }

    /// The line or the plane of these vectors. Nil for a point and for all of space.
    private static func flat(_ vectors: [Place3], holding tips: [Place3]) -> Flat? {
        guard !vectors.isEmpty else { return nil }
        let base = SpaceMap(simd_double3x3(columns: (vectors[0], vectors.count > 1 ? vectors[1] : .zero, vectors.count > 2 ? vectors[2] : .zero))).image
        switch base.count {
        case 1:
            let far = tips.map { simd_reduce_max(simd_abs($0)) }.max() ?? 0
            return .line(base[0] / simd_reduce_max(simd_abs(base[0])) * max(2.2, far + 0.6))
        case 2:
            let normal = simd_normalize(simd_cross(base[0], base[1]))
            return .patch(SpacePatch(base[0], base[1], holding: tips.filter { abs(simd_dot($0, normal)) < 1e-6 }))
        default: return nil
        }
    }
}
