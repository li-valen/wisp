/// Finds the few places in a whole picture that are worth a closer look. A handful of the thing's pixels are tried at every
/// place, the most unusual ones first, so that nearly all places are out after one or two.
struct PatchProbes {
    private struct Probe {
        let x: Int
        let y: Int
        let darkest: UInt8
        /// How much lighter it may be.
        let span: UInt8
        /// How many pixels of the picture would pass.
        let passes: Int

        var shades: ClosedRange<UInt8> { darkest...(darkest + span) }
    }

    private static let most = 24
    /// Of a large thing, only this many cells are looked through for unusual pixels.
    private static let mostCells = 64
    /// Places are tried in stretches of this many.
    private static let stretch = 256
    /// With more than this the thing is something that repeats all over the picture.
    private static let mostMoves = 2_000
    /// Only every so many pixels are counted, to find out which shades are rare.
    private static let sampling = 31

    private let probes: [Probe]
    private let thing: PixelRect

    init(for look: PatchLook, in picture: SoftPatch) {
        let counts = Self.counts(of: picture)
        thing = look.own.reduce(look.own[0].area) { $0.union($1.area) }
        let detailed = look.own.filter(\.isDetailed)
        let step = max(detailed.count / Self.mostCells, 1)
        probes = Array(stride(from: 0, to: detailed.count, by: step)
            .flatMap { Self.probes(of: detailed[$0], look.soft, counts) }
            .sorted { $0.passes < $1.passes }.prefix(Self.most))
    }

    /// Every move that takes the thing to a place where all probes pass. Nil when there are too many, or no probes.
    func moves(in picture: SoftPatch) -> [PatchMove]? {
        guard !probes.isEmpty else { return nil }
        let inner = picture.area.padded(by: -1)
        let (first, last) = (inner.x - thing.x, inner.maxX - thing.maxX)
        guard first <= last, inner.y - thing.y <= inner.maxY - thing.maxY else { return [] }
        var moves: [PatchMove] = []
        var passed = [UInt8](repeating: 0, count: Self.stretch)
        for down in (inner.y - thing.y)...(inner.maxY - thing.maxY) {
            for right in stride(from: first, through: last, by: Self.stretch) {
                let count = min(Self.stretch, last - right + 1)
                guard passes(from: PatchMove(right: right, down: down), count, picture, &passed) else { continue }
                moves += (0..<count).filter { passed[$0] != 0 }.map { PatchMove(right: right + $0, down: down) }
            }
            if moves.count > Self.mostMoves { return nil }
        }
        return moves
    }

    /// Notes which of the next `count` moves pass. False when none does.
    private func passes(from move: PatchMove, _ count: Int, _ picture: SoftPatch, _ passed: inout [UInt8]) -> Bool {
        picture.bytes.withUnsafeBufferPointer { pixels in
            passed.withUnsafeMutableBufferPointer { passed in
                for x in 0..<count { passed[x] = 1 }
                for probe in probes {
                    let start = picture.index(x: probe.x + move.right, y: probe.y + move.down)
                    let tried = UnsafeBufferPointer(rebasing: pixels[start..<(start + count)])
                    let (darkest, span) = (probe.darkest, probe.span)
                    var any: UInt8 = 0
                    for x in 0..<count {
                        let passes: UInt8 = tried[x] &- darkest <= span ? 1 : 0
                        passed[x] &= passes
                        any |= passed[x]
                    }
                    if any == 0 { return false }
                }
                return true
            }
        }
    }

    // MARK: - Choosing

    /// How many pixels have a shade below each one.
    private static func counts(of picture: SoftPatch) -> [Int] {
        var counts = [Int](repeating: 0, count: 257)
        for index in stride(from: 0, to: picture.bytes.count, by: sampling) { counts[Int(picture.bytes[index]) + 1] += 1 }
        for shade in 1...256 { counts[shade] += counts[shade - 1] }
        return counts
    }

    /// The most unusual pixel of the cell, and the most unusual one that is clearly lighter or darker than that.
    private static func probes(of cell: PatchLook.Cell, _ soft: SoftPatch, _ counts: [Int]) -> [Probe] {
        // As much as a shift by a fraction of a pixel and the scaling can change, and a little more. Too little, and things
        // are overlooked; too much only costs time, as every place is compared properly afterwards.
        let slack = 4 + Int(cell.contrast) / 3
        let all = (cell.area.y..<cell.area.maxY).flatMap { y in
            (cell.area.x..<cell.area.maxX).map { probe(x: $0, y: y, soft, slack, counts) }
        }
        guard let first = all.min(by: { $0.passes < $1.passes }) else { return [] }
        let second = all.filter { !$0.shades.overlaps(first.shades) }.min { $0.passes < $1.passes }
        return [first] + (second.map { [$0] } ?? [])
    }

    private static func probe(x: Int, y: Int, _ soft: SoftPatch, _ slack: Int, _ counts: [Int]) -> Probe {
        let index = soft.index(x: x, y: y)
        let own = soft.bytes[index]
        let (left, right) = (soft.bytes[index - 1], soft.bytes[index + 1])
        let (above, below) = (soft.bytes[index - soft.area.width], soft.bytes[index + soft.area.width])
        // Half way to each neighbour is as far as a place can be off.
        let (darkest, lightest) = (min(own, left, right, min(above, below)), max(own, left, right, max(above, below)))
        let low = max((Int(own) + Int(darkest)) / 2 - slack, 0)
        let high = min((Int(own) + Int(lightest)) / 2 + slack, 255)
        return Probe(x: x, y: y, darkest: UInt8(low), span: UInt8(high - low), passes: counts[high + 1] - counts[low])
    }
}
