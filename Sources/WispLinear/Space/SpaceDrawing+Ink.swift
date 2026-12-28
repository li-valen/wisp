import CoreGraphics
import Foundation
import simd
import WispCanvas
import WispVisuals

extension SpaceDrawing {
    /// Names of what the matrix makes come when it is nearly done.
    private static let coming = (from: 0.82, to: 1.0)
    private static let revealing = (from: 0.45, to: 1.0)

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let turn: Double
        if case let .stamp(_, _, _, angle) = figure.form { turn = angle } else { turn = 0 }
        let pen = SpacePen(camera: camera(around: middle, turn: turn), brush: brush, seed: figure.id)
        guard let way else { return seen(pen, figure.reach) + names(pen, nil, figure.reach) }
        let map = way.map(at: figure.reach)
        return moved(pen, map, figure.reach) + names(pen, map, figure.reach)
    }

    // MARK: - Vectors on their own

    private func seen(_ pen: SpacePen, _ reach: Double) -> [InkMark] {
        let normals = spans.compactMap { flat -> Place3? in if case let .patch(patch) = flat { return patch.normal } else { return nil } }
        func isHidden(_ tip: Place3) -> Bool { normals.contains { !pen.camera.isInFront(tip, ofPlaneAcross: $0) } }
        let grown = vectors.map { Pointer(name: $0.name, tip: $0.tip * reach, color: $0.color) }.sorted { simd_dot($0.tip, pen.camera.toward) < simd_dot($1.tip, pen.camera.toward) }
        let presence = Ease.ramp(reach, Self.revealing.from, Self.revealing.to)
        let below = spans.flatMap { pen.flat($0, above: false, isDotted: false) }.map { $0.faded(presence) }
        let above = spans.flatMap { pen.flat($0, above: true, isDotted: false) }.map { $0.faded(presence) }
        return below + pen.floor(floor, axes) + grown.flatMap { pen.shadow($0.tip) } + grown.filter { isHidden($0.tip) }.flatMap(pen.arrow) + above
            + pen.upright(axes.z) + grown.filter { !isHidden($0.tip) }.flatMap(pen.arrow) + pen.origin()
    }

    // MARK: - What a matrix does

    private func moved(_ pen: SpacePen, _ map: SpaceMap, _ reach: Double) -> [InkMark] {
        let presence = Ease.ramp(reach, Self.revealing.from, Self.revealing.to)
        func half(_ above: Bool) -> [InkMark] {
            (image.map { pen.flat($0, above: above, isDotted: false) } ?? []).map { $0.faded(presence) }
                + (hinge.map { pen.flat($0, above: above, isDotted: false) } ?? []) + (kernel.map { pen.flat($0, above: above, isDotted: true) } ?? [])
        }
        let before = vectors.map { pen.thin($0.tip) }.flatMap { $0 }
        let paths = image == nil ? [] : vectors.flatMap { pen.path(from: $0.tip, to: map($0.tip)) }
        let after = vectors.flatMap { pen.arrow(Pointer(name: $0.name, tip: map($0.tip), color: nil)) }
        return half(false) + pen.floor(floor, axes) + pen.upright(axes.z) + pen.cube(.identity, side, isStart: true) + half(true) + beads(pen, map)
            + pen.cube(map, side, isStart: false) + inFront(pen) + pen.columns(map, side) + before + paths + after + pen.origin()
    }

    /// The part of the line in the middle of a turn that has left the cube on the side of whoever looks at it.
    private func inFront(_ pen: SpacePen) -> [InkMark] {
        guard case let .line(end)? = hinge else { return [] }
        let tip = simd_dot(end, pen.camera.toward) < 0 ? -end : end
        guard simd_reduce_min(tip) >= 0, tip.z > 0 else { return [] }
        return pen.stay(from: tip * min(1, side / simd_reduce_max(tip)), to: tip)
    }

    /// A few places of what is lost, on their way to zero.
    private func beads(_ pen: SpacePen, _ map: SpaceMap) -> [InkMark] {
        guard case let .line(end)? = kernel else { return [] }
        let step = simd_normalize(end) * 0.75
        let last = Int(simd_length(end) / 0.75)
        return [pen.beads((-last ... last).filter { $0 != 0 }.map { map(step * Double($0)) })]
    }

    // MARK: - Names

    private func names(_ pen: SpacePen, _ map: SpaceMap?, _ reach: Double) -> [InkMark] {
        labels.flatMap { label -> [InkMark] in
            let coming = Ease.ramp(reach, Self.coming.from, Self.coming.to)
            switch label.host {
            case let .axis(place): return [pen.name(label, at: place)]
            case let .start(place): return [pen.name(label, at: place).faded(map == nil ? coming : 1)]
            case let .moving(place): return [pen.name(label, at: map?(place) ?? place).faded(coming)]
            case let .end(place): return [pen.name(label, at: place).faded(coming)]
            }
        }
    }
}
