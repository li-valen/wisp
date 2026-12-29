import Metal
import simd

/// A model ready to be drawn. It costs a little to make, and nothing of it changes while it turns.
final class ModelCast: @unchecked Sendable {
    let model: Model
    let corners, faces: MTLBuffer?
    /// The faces of each part among all of them, three numbers for each.
    let ranges: [Range<Int>]
    private let contours: [Contours]

    init(_ model: Model, on device: MTLDevice) {
        self.model = model
        contours = model.parts.map { Contours($0.solid.mesh) }
        var (corners, faces, ranges) = ([Float](), [UInt32](), [Range<Int>]())
        for part in model.parts {
            let (mesh, start, first) = (part.solid.mesh, UInt32(corners.count / 9), faces.count)
            corners += mesh.corners.flatMap { [$0.place.x, $0.place.y, $0.place.z, $0.normal.x, $0.normal.y, $0.normal.z, $0.hatch, $0.cut, $0.pen] }
            faces += mesh.faces.flatMap { [$0.x + start, $0.y + start, $0.z + start] }
            ranges.append(first ..< faces.count)
        }
        self.ranges = ranges
        self.corners = corners.isEmpty ? nil : device.makeBuffer(bytes: corners, length: corners.count * 4)
        self.faces = faces.isEmpty ? nil : device.makeBuffer(bytes: faces, length: faces.count * 4)
    }

    func posed(_ pose: ModelPose) -> [PosedPart] {
        zip(model.parts, contours).map { PosedPart(placement: $0.place(in: pose), contours: $1, creases: $0.solid.mesh.creases) }
    }
}
