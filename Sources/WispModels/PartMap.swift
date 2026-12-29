import CoreGraphics
import simd

/// Which part of a model is where in its picture, for clicks and for the lines to names. A small picture of numbers, worked out without Metal in a moment.
struct PartMap {
    /// Points for each of its pixels. Nobody clicks more exactly than that.
    private static let grain: Float = 2
    /// A line of light is as wide as this many pixels to each side, or nobody would hit it.
    private static let reach = 1

    private let width, height: Int
    private let model: Model, pose: ModelPose, lens: Lens
    private var numbers: [Int16], depths: [Float]

    /// - Parameter meant: Glass only counts where there is nothing behind it, but for this part.
    init(_ model: Model, from view: Viewpoint, pose: ModelPose, size: CGSize, meant: String? = nil) {
        (self.model, self.pose) = (model, pose)
        lens = Lens(model, from: view, pose: pose, size: CGSize(width: size.width / CGFloat(Self.grain), height: size.height / CGFloat(Self.grain)))
        (width, height) = (max(Int(Float(size.width) / Self.grain), 1), max(Int(Float(size.height) / Self.grain), 1))
        (numbers, depths) = (Array(repeating: -1, count: width * height), Array(repeating: .infinity, count: width * height))
        func isSolid(_ part: ModelPart) -> Bool { part.paint.cover == 1 || part.id == meant }
        for (number, part) in model.parts.enumerated() where isSolid(part) { lay(part, Int16(number)) }
        for (number, part) in model.parts.enumerated() where !isSolid(part) { lay(part, Int16(number), onlyWhereFree: true) }
    }

    /// The part at a point of the picture, from its top left corner.
    func part(at point: CGPoint) -> ModelPart? {
        let (x, y) = (Int((Float(point.x) / Self.grain).rounded(.down)), Int((Float(point.y) / Self.grain).rounded(.down)))
        guard x >= 0, y >= 0, x < width, y < height, numbers[y * width + x] >= 0 else { return nil }
        return model.parts[Int(numbers[y * width + x])]
    }

    /// The place on a part where the line to its name ends: well inside of what can be seen of it, and near the middle of that. In the space of the part, so that it
    /// goes along as the model turns. If nothing of it can be seen, the line goes to where it is.
    func spot(on id: String) -> Place? {
        guard let number = model.parts.firstIndex(where: { $0.id == id }) else { return nil }
        let part = model.parts[number], back = part.place(in: pose).inverse
        let inside = depth(inside: Int16(number)), seen = numbers.indices.filter { inside[$0] > 0 }
        guard !seen.isEmpty else { return part.solid.mesh.middle }
        let sum = seen.reduce(SIMD2<Float>.zero) { $0 + spot($1) }, middle = sum / Float(seen.count)
        let best = seen.min { a, b in
            func way(_ at: Int) -> Float { simd_distance(spot(at), middle) - Float(min(inside[at], 5)) * 9 }
            return way(a) < way(b)
        }
        return best.map { back.point(lens.eye + lens.ray(through: spot($0)) * (depths[$0] / simd_dot(lens.ray(through: spot($0)), -lens.back))) }
    }

    private func spot(_ index: Int) -> SIMD2<Float> { SIMD2(Float(index % width) + 0.5, Float(index / width) + 0.5) }

    /// How many pixels it is from each pixel of a part to its edge, up and down or across.
    private func depth(inside number: Int16) -> [Int] {
        var depth = numbers.map { $0 == number ? Int.max / 2 : 0 }
        func at(_ x: Int, _ y: Int) -> Int { x < 0 || y < 0 || x >= width || y >= height ? 0 : depth[y * width + x] }
        for y in 0 ..< height { for x in 0 ..< width where depth[y * width + x] > 0 { depth[y * width + x] = min(depth[y * width + x], at(x - 1, y) + 1, at(x, y - 1) + 1) } }
        for y in (0 ..< height).reversed() {
            for x in (0 ..< width).reversed() where depth[y * width + x] > 0 { depth[y * width + x] = min(depth[y * width + x], at(x + 1, y) + 1, at(x, y + 1) + 1) }
        }
        return depth
    }

    // MARK: - Laying the parts down

    private mutating func lay(_ part: ModelPart, _ number: Int16, onlyWhereFree: Bool = false) {
        let mesh = part.solid.mesh, placement = part.place(in: pose)
        let corners = mesh.corners.map { lens.pixel(placement.point($0.place)) }
        for face in mesh.faces { lay(corners[Int(face.x)], corners[Int(face.y)], corners[Int(face.z)], number, onlyWhereFree) }
        guard part.paint.isLight else { return }
        for crease in mesh.creases {
            let line = crease.points.map { lens.pixel(placement.point($0)) }
            for (from, to) in zip(line, line.dropFirst()) { lay(from, to, number) }
        }
    }

    private mutating func lay(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ number: Int16, _ onlyWhereFree: Bool) {
        let size = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        guard abs(size) > 1e-6 else { return }
        let low = simd_min(a, simd_min(b, c)), high = simd_max(a, simd_max(b, c))
        let (left, right) = (max(Int((low.x - 0.5).rounded(.up)), 0), min(Int((high.x - 0.5).rounded(.down)), width - 1))
        let (top, bottom) = (max(Int((low.y - 0.5).rounded(.up)), 0), min(Int((high.y - 0.5).rounded(.down)), height - 1))
        guard left <= right, top <= bottom else { return }
        for y in top ... bottom {
            for x in left ... right {
                let (px, py) = (Float(x) + 0.5, Float(y) + 0.5)
                let u = ((px - a.x) * (c.y - a.y) - (py - a.y) * (c.x - a.x)) / size, v = ((b.x - a.x) * (py - a.y) - (b.y - a.y) * (px - a.x)) / size
                guard u >= -1e-4, v >= -1e-4, u + v <= 1.0001 else { continue }
                put(number, x, y, a.z + (b.z - a.z) * u + (c.z - a.z) * v, onlyWhereFree)
            }
        }
    }

    private mutating func lay(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ number: Int16) {
        let steps = max(Int(max(abs(to.x - from.x), abs(to.y - from.y))), 1)
        for step in 0 ... steps {
            let place = from + (to - from) * (Float(step) / Float(steps)), (x, y) = (Int(place.x), Int(place.y))
            for (across, down) in [(0, 0), (Self.reach, 0), (-Self.reach, 0), (0, Self.reach), (0, -Self.reach)] where (0 ..< width).contains(x + across) && (0 ..< height).contains(y + down) {
                put(number, x + across, y + down, place.z, false)
            }
        }
    }

    private mutating func put(_ number: Int16, _ x: Int, _ y: Int, _ depth: Float, _ onlyWhereFree: Bool) {
        let index = y * width + x
        let isFree = numbers[index] < 0 || numbers[index] == number
        guard depth < depths[index], isFree || !onlyWhereFree else { return }
        (numbers[index], depths[index]) = (number, depth)
    }
}

private extension Mesh {
    var middle: Place { corners.isEmpty ? .zero : corners.reduce(.zero) { $0 + $1.place } / Float(corners.count) }
}

public extension Model {
    /// The part that somebody clicks on. Glass only counts if there is nothing behind it.
    /// - Parameter point: From the top left corner of a picture of this size.
    func part(at point: CGPoint, from view: Viewpoint, pose: ModelPose = .rest, size: CGSize) -> ModelPart? {
        PartMap(self, from: view, pose: pose, size: size).part(at: point)
    }

    /// Where the line to a name ends, and a place for the name beside the model. Nil if there is no such part.
    func name(of id: String, from view: Viewpoint, pose: ModelPose = .rest, size: CGSize) -> (spot: CGPoint, place: CGPoint)? {
        let map = PartMap(self, from: view, pose: pose, size: size, meant: id)
        guard let part = parts.first(where: { $0.id == id }), let anchor = map.spot(on: id) else { return nil }
        let spot = point(of: anchor, on: id, from: view, pose: pose, size: size)
        return (spot, ModelName.place(for: part.name, spot: spot, in: size) { map.part(at: $0) == nil })
    }

    /// Where a place on a part is in the picture.
    internal func point(of place: Place, on id: String, from view: Viewpoint, pose: ModelPose, size: CGSize) -> CGPoint {
        let lens = Lens(self, from: view, pose: pose, size: size), pixel = lens.pixel(parts.first { $0.id == id }?.place(in: pose).point(place) ?? place)
        return CGPoint(x: CGFloat(pixel.x), y: CGFloat(pixel.y))
    }
}
