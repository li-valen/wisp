import simd

/// One corner of the ribbon that a stroke is drawn on. The same layout as `StrokeCorner` in the shaders.
struct StrokeCorner {
    /// In pixels, on the line and not beside it.
    var spine: SIMD2<Float>
    /// From the line to this corner.
    var side: SIMD2<Float>
    /// Where the line would be if a machine drew it, and which way it goes. That is asked whether it can be seen.
    var truth: SIMD2<Float>, way: SIMD2<Float>
    /// Pixels across the line and past its nearest end.
    var across: Float, beyond: Float
    var halfWidth: Float
    var depth: Float
    /// How much farther away the line is with each pixel that it goes on.
    var lean: Float
    /// The number of the part, and 1 if it is lit, or 2 if its lines are coral.
    var part: Float, lit: Float
    var spare: Float = 0
}

/// Everything that the pen draws of a model, from one side.
///
/// A line is heavier where the form turns away from the light and thins out toward it, runs a little past a corner, and leaves the true line by less
/// than its own width. That is what makes a drawing of it, and no plan of a machine.
struct StrokeMaker {
    let lens: Lens
    /// Pixels for each point.
    let scale: Float
    /// How large the model is, for the unevenness of the hand.
    let reach: Float

    /// In points.
    private enum Weight {
        static let outline: Float = 2, inner: Float = 1.05, line: Float = 1.5
        static let spacing: Float = 3.5, taper: Float = 13, past: Float = 1.2
        /// How far the hand leaves the line, slowly and quickly.
        static let bow: Float = 0.75, tremble: Float = 0.28
    }
    private static let light = simd_normalize(SIMD2<Float>(-0.62, 0.78)), nib: Float = -0.7

    /// A point of a line on its way to the paper.
    private struct Knot {
        var place: Place
        /// Which way the outside is, or nothing.
        var outward: Place
        var weight: Float
    }

    func strokes(of part: PosedPart, number: Int, tone: Float, into corners: inout [StrokeCorner]) {
        let eye = part.placement.inverse.point(lens.eye)
        let seed = UInt32(number * 97)
        for (index, line) in part.contours.lines(from: eye).enumerated() {
            let knots = zip(line.points, line.normals).map { Knot(place: $0, outward: $1, weight: Weight.outline * line.weight) }
            draw(knots, isClosed: line.isClosed, isCorner: false, part, number, tone, seed: seed &+ UInt32(index), into: &corners)
        }
        for (index, crease) in part.creases.enumerated() where crease.weight > 0 {
            for run in runs(of: crease, from: eye) {
                draw(run.knots, isClosed: run.isClosed, isCorner: !run.isClosed && !crease.isClosed, part, number, tone, seed: seed &+ UInt32(index &* 7 &+ 13), into: &corners)
            }
        }
    }

    /// The pieces of an edge of which at least one side looks at us. Between two sides that both do it is a thinner line.
    private func runs(of crease: Crease, from eye: Place) -> [(knots: [Knot], isClosed: Bool)] {
        let knots = crease.points.indices.map { at -> Knot? in
            let way = eye - crease.points[at], (left, right) = (crease.left[at], crease.right[at])
            if left == .zero { return Knot(place: crease.points[at], outward: .zero, weight: Weight.line * crease.weight) }
            let (a, b) = (simd_dot(left, way) > 0, simd_dot(right, way) > 0)
            guard a || b else { return nil }
            let isOutline = a != b
            return Knot(place: crease.points[at], outward: isOutline ? (a ? right : left) : .zero, weight: (isOutline ? Weight.outline : Weight.inner) * crease.weight)
        }
        guard knots.contains(where: { $0 == nil }) else { return [(knots.compactMap { $0 }, crease.isClosed)] }
        // It starts behind, so that no piece is cut in two.
        let start = crease.isClosed ? knots.firstIndex { $0 == nil } ?? 0 : 0
        let turned = Array(knots[start...] + knots[..<start]) + [nil]
        var runs: [(knots: [Knot], isClosed: Bool)] = [], run: [Knot] = []
        for knot in turned {
            if let knot { run.append(knot) } else {
                if run.count > 1 { runs.append((run, false)) }
                run = []
            }
        }
        return runs
    }

    // MARK: - From a line to a stroke

    private func draw(_ knots: [Knot], isClosed: Bool, isCorner: Bool, _ part: PosedPart, _ number: Int, _ tone: Float, seed: UInt32, into corners: inout [StrokeCorner]) {
        let line = resampled(isClosed ? knots + knots.prefix(1) : knots, part.placement)
        guard line.count > 1 else { return }
        let ways = line.indices.map { at -> SIMD2<Float> in
            let (from, to) = (line[max(at - 1, 0)].pixel, line[min(at + 1, line.count - 1)].pixel)
            let way = SIMD2(to.x - from.x, to.y - from.y), length = simd_length(way)
            return length > 1e-4 ? way / length : SIMD2(1, 0)
        }
        let length = line[line.count - 1].length, isLong = length > Weight.taper * scale * 2.5
        var spines = line.indices.map { at -> SIMD2<Float> in
            let knot = line[at], normal = SIMD2(-ways[at].y, ways[at].x), place = knot.knot.place / reach
            // The ends stay where they are, or corners would come apart.
            let free = isClosed ? 1 : min(1, min(knot.length, length - knot.length) / (18 * scale))
            let stray = Hand.drift(place * 2.6, seed) * Weight.bow + Hand.drift(place * 9, seed &+ 5) * Weight.tremble
            return SIMD2(knot.pixel.x, knot.pixel.y) + normal * stray * scale * free
        }
        if isCorner, isLong {
            spines[0] -= ways[0] * Weight.past * scale
            spines[spines.count - 1] += ways[ways.count - 1] * Weight.past * scale
        }
        let widths = line.indices.map { at in width(line[at], way: ways[at], length: length, isClosed: isClosed, part, seed) }
        ribbon(spines, ways, widths, line.map(\.pixel), Float(number), tone, into: &corners)
    }

    private struct Sample {
        let knot: Knot
        let pixel: SIMD3<Float>
        /// From the start, in pixels.
        let length: Float
    }

    /// The same line with a point every few pixels, so that the hand has something to stray with.
    private func resampled(_ knots: [Knot], _ placement: Placement) -> [Sample] {
        let pixels = knots.map { lens.pixel(placement.point($0.place)) }, spacing = Weight.spacing * scale
        var samples = [Sample(knot: knots[0], pixel: pixels[0], length: 0)], length: Float = 0
        for at in 1 ..< knots.count {
            let (from, to) = (pixels[at - 1], pixels[at]), step = simd_length(SIMD2(to.x - from.x, to.y - from.y))
            guard step + length - samples[samples.count - 1].length >= spacing * 0.5 || at == knots.count - 1 else {
                length += step
                continue
            }
            let count = max(1, Int(step / spacing))
            for piece in 1 ... count {
                let part = Float(piece) / Float(count), (a, b) = (knots[at - 1], knots[at])
                let knot = Knot(place: a.place + (b.place - a.place) * part, outward: b.outward, weight: a.weight + (b.weight - a.weight) * part)
                // Not halfway between two pixels: what is far away is closer together on paper.
                samples.append(Sample(knot: knot, pixel: lens.pixel(placement.point(knot.place)), length: length + step * part))
            }
            length += step
        }
        return samples
    }

    private func width(_ sample: Sample, way: SIMD2<Float>, length: Float, isClosed: Bool, _ part: PosedPart, _ seed: UInt32) -> Float {
        let nib = 1 + 0.16 * cos(2 * (atan2(way.y, way.x) - Self.nib))
        let pressure = 1 + 0.16 * Hand.drift(sample.knot.place / reach * 3.1, seed &+ 11)
        let outward = part.placement.direction(sample.knot.outward), flat = SIMD2(simd_dot(outward, lens.right), simd_dot(outward, lens.up))
        let shade = simd_length_squared(flat) > 1e-6 ? 1 - 0.42 * simd_dot(flat, Self.light) : 1
        // What is near is drawn with more pressure than what is far.
        let near = 1 + max(-0.3, min(0.22, (lens.distance - sample.pixel.z) / reach * 0.26))
        let ends = isClosed ? 1 : min(1, 0.42 + 0.58 * min(sample.length, length - sample.length) / (min(Weight.taper * scale, length * 0.3) + 0.01))
        return sample.knot.weight * scale * nib * pressure * shade * near * ends / 2
    }

    private func ribbon(_ spines: [SIMD2<Float>], _ ways: [SIMD2<Float>], _ widths: [Float], _ pixels: [SIMD3<Float>], _ part: Float, _ lit: Float, into corners: inout [StrokeCorner]) {
        let soft: Float = 1.2
        func lean(_ at: Int) -> Float {
            let (from, to) = (max(at - 1, 0), min(at + 1, spines.count - 1)), length = simd_distance(spines[from], spines[to])
            return length > 0.5 ? (pixels[to].z - pixels[from].z) / length : 0
        }
        func pair(_ at: Int, beyond: Float, along: SIMD2<Float>) -> (StrokeCorner, StrokeCorner) {
            let normal = SIMD2(-ways[at].y, ways[at].x), reach = widths[at] + soft
            func corner(_ side: Float) -> StrokeCorner {
                StrokeCorner(
                    spine: spines[at], side: normal * side * reach + along, truth: SIMD2(pixels[at].x, pixels[at].y), way: ways[at], across: side * reach, beyond: beyond,
                    halfWidth: widths[at], depth: pixels[at].z, lean: lean(at), part: part, lit: lit
                )
            }
            return (corner(-1), corner(1))
        }
        let last = spines.count - 1, (start, end) = (widths[0] + soft, widths[last] + soft)
        let pairs = [pair(0, beyond: start, along: -ways[0] * start)] + spines.indices.map { pair($0, beyond: 0, along: .zero) } + [pair(last, beyond: end, along: ways[last] * end)]
        for at in 1 ..< pairs.count {
            let ((a, b), (c, d)) = (pairs[at - 1], pairs[at])
            corners += [a, b, c, b, d, c]
        }
    }
}

/// A part where it is now.
struct PosedPart {
    let placement: Placement
    let contours: Contours
    let creases: [Crease]
}
