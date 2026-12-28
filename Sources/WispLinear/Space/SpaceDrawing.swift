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
        /// Before and after the matrix, in numbers of the picture.
        let tip: Place3
        let color: Int?
    }

    /// A thing with one, two or three dimensions through the origin.
    enum Flat: Sendable {
        case line(Place3)
        case patch(SpacePatch)
    }

    private enum Metrics {
        /// Room for names around the drawing, in points.
        static let margin = CGSize(width: 34, height: 20)
        static let mostSteps = 4.5
        static let floor = 1.0
        static let axis = 0.55
    }

    let size: CGSize
    let way: SpaceWay?
    /// How much one square is, 1 unless the numbers are large.
    let unit: Double
    let vectors: [Pointer]
    let spans: [Flat]
    /// What a matrix leaves, and what it takes to zero. Nil when it keeps all of space.
    let image: Flat?
    let kernel: Flat?
    let floor: (x: ClosedRange<Double>, y: ClosedRange<Double>)
    let axes: Place3
    let labels: [SpaceLabel]
    private let scale: Double
    /// From the middle of the drawing to the origin.
    private let origin: CGVector

    init(_ word: SpaceWord, in box: CGSize) {
        let tips = word.vectors.map(\.tip)
        let ends = tips.compactMap { word.map?($0) }
        let columns = word.map?.columns ?? []
        let most = (tips + ends + columns).map { simd_reduce_max(simd_abs($0)) }.max() ?? 1
        let unit = Self.unit(for: most)
        self.unit = unit
        way = word.map.map(SpaceWay.init)
        vectors = word.vectors.enumerated().map { Pointer(name: $1.name, tip: $1.tip / unit, color: word.map == nil ? $0 : nil) }
        let (tipsNow, endsNow) = (tips.map { $0 / unit }, ends.map { $0 / unit })
        spans = word.spans.compactMap { numbers in Self.flat(numbers.map { tipsNow[$0] }, holding: tipsNow) }
        image = word.map.flatMap { $0.image.count == 3 ? nil : Self.flat($0.image, holding: endsNow) }
        kernel = word.map.flatMap { Self.flat($0.kernel, holding: []) }
        let corners = tipsNow + endsNow + (word.map.map(Self.cube) ?? []) + [Place3(2, 2, 1.4)]
        let far = corners.reduce(Place3.zero) { simd_max($0, $1) }, near = corners.reduce(Place3.zero) { simd_min($0, $1) }
        let floor = (x: min(-Metrics.floor, near.x.rounded(.down)) ... far.x.rounded(.up), y: min(-Metrics.floor, near.y.rounded(.down)) ... far.y.rounded(.up))
        let axes = Place3(floor.x.upperBound, floor.y.upperBound, far.z) + Place3(repeating: Metrics.axis)
        (self.floor, self.axes) = (floor, axes)
        // Everything that will ever be seen, so that nothing has to be cut or moved later.
        let ground = [floor.x.lowerBound, floor.x.upperBound].flatMap { x in [floor.y.lowerBound, floor.y.upperBound].map { Place3(x, $0, 0) } }
        let flats = (spans + [image, kernel].compactMap { $0 }).flatMap(Self.corners)
        let all = corners + ground + flats + [Place3(axes.x, 0, 0), Place3(0, axes.y, 0), Place3(0, 0, axes.z)]
        let camera = SpaceCamera()
        let places = all.map(camera.point)
        let (left, right) = (places.map(\.x).min() ?? 0, places.map(\.x).max() ?? 1)
        let (top, bottom) = (places.map(\.y).min() ?? 0, places.map(\.y).max() ?? 1)
        scale = Double(max(20, min((box.width - Metrics.margin.width * 2) / (right - left), (box.height - Metrics.margin.height * 2) / (bottom - top))))
        size = CGSize(width: (right - left) * scale + Metrics.margin.width * 2, height: (bottom - top) * scale + Metrics.margin.height * 2)
        origin = CGVector(dx: -(left + right) / 2 * scale, dy: -(top + bottom) / 2 * scale)
        labels = SpaceLabel.plan(word, tips: tipsNow, ends: endsNow, image: image, kernel: kernel, axes: axes, unit: unit, camera: SpaceCamera(scale: scale))
    }

    /// `turn` is how far it still is from where one looks at it in the end.
    func camera(around middle: CGPoint, turn: Double) -> SpaceCamera { SpaceCamera(turn: turn, scale: scale, origin: middle + origin) }

    /// 1, 2, 5, 10 and so on, so that a few squares are enough for the largest number.
    private static func unit(for most: Double) -> Double {
        let steps = (0 ..< 4).lazy.flatMap { power in [1.0, 2, 5].map { $0 * pow(10, Double(power)) } }
        return steps.first { most / $0 <= Metrics.mostSteps } ?? 1000
    }

    private static func cube(_ map: SpaceMap) -> [Place3] {
        (0 ..< 8).map { corner in map(Place3(Double(corner & 1), Double(corner >> 1 & 1), Double(corner >> 2 & 1))) }
    }

    /// The line or the plane of these vectors. Nil for a point and for all of space.
    private static func flat(_ vectors: [Place3], holding tips: [Place3]) -> Flat? {
        guard !vectors.isEmpty else { return nil }
        let map = SpaceMap(simd_double3x3(columns: (vectors[0], vectors.count > 1 ? vectors[1] : .zero, vectors.count > 2 ? vectors[2] : .zero)))
        let base = map.image
        let far = tips.map { simd_reduce_max(simd_abs($0)) }.max() ?? 0
        switch base.count {
        case 1: return .line(base[0] / simd_reduce_max(simd_abs(base[0])) * max(2, far + 0.6))
        case 2:
            let patch = SpacePatch(base[0], base[1], least: 2, holding: [])
            let normal = patch.normal
            return .patch(SpacePatch(base[0], base[1], least: 2, holding: tips.filter { abs(simd_dot($0, normal)) < 1e-6 }))
        default: return nil
        }
    }

    private static func corners(_ flat: Flat) -> [Place3] {
        switch flat {
        case let .line(end): return [end, -end]
        case let .patch(patch): return patch.corners
        }
    }
}
