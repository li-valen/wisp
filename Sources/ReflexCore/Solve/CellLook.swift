import LiveWatchCore

/// How one cell looks: its ground, and what stands on it. So a piece is the same on a light and a dark field, and with a mark on the field below it.
struct CellLook: Equatable, Sendable {
    static let side = 20
    /// So far from the ground a color has to be to belong to what stands on it, all three colors together.
    private static let stands = 75

    /// Four values a point: red, green, blue, and whether it is no ground.
    private let points: [Int16]
    /// The same from the middle of the thing. Lines of two widths put a digit a pixel further here than there.
    private let centered: [Int16]
    let ground: PixelColor
    /// How many of the points are no ground.
    let ink: Int
    /// The mean color of what stands there, or the ground if nothing does.
    let inkColor: PixelColor
    private static let colorWeight = 0.5

    /// How far its middle is from that of the cell, in parts of a cell.
    private let shift: (x: Double, y: Double)

    static func == (one: CellLook, other: CellLook) -> Bool { one.points == other.points && one.ground == other.ground && one.shift == other.shift }

    /// Without the rim of a cell, where lines run, and gaps between tiles.
    static func inner(_ box: PixelRect) -> PixelRect { box.padded(by: -max(1, min(box.width, box.height) * 12 / 100)) }

    /// - Parameter box: The whole cell. Its rim is left out: lines run there.
    init(_ picture: ColorPicture, _ box: PixelRect) {
        let inner = Self.inner(box).intersection(picture.frame) ?? PixelRect(x: picture.frame.x, y: picture.frame.y, width: 1, height: 1)
        let colors = Self.colors(picture, inner, around: (0, 0), nil), ground = Self.ground(colors)
        let off = Self.middle(picture, inner, ground), points = Self.points(colors, ground)
        let ink = stride(from: 3, to: points.count, by: 4).reduce(0) { $0 + Int(points[$1]) }
        (self.points, self.ground, self.ink, inkColor) = (points, ground, ink, Self.meanInk(points, ink) ?? ground)
        centered = off == (0, 0) ? points : Self.points(Self.colors(picture, inner, around: off, ground), ground)
        shift = (Double(off.x) / Double(inner.width), Double(off.y) / Double(inner.height))
    }

    private static func points(_ colors: [PixelColor], _ ground: PixelColor) -> [Int16] {
        colors.flatMap { [Int16($0.red), Int16($0.green), Int16($0.blue), $0.distance(to: ground) > stands ? 1 : 0] }
    }

    /// From the middle of the cell to that of its ink, in pixels, and never far.
    private static func middle(_ picture: ColorPicture, _ box: PixelRect, _ ground: PixelColor) -> (x: Int, y: Int) {
        var (x, y, whole) = (0, 0, 0)
        for row in box.y..<box.maxY {
            for column in box.x..<box.maxX {
                let weight = min(picture.color(column, row).distance(to: ground), 300)
                guard weight > stands else { continue }
                (x, y, whole) = (x + (column - box.x) * weight, y + (row - box.y) * weight, whole + weight)
            }
        }
        guard whole > box.area else { return (0, 0) }
        let most = (box.width / 6, box.height / 6), half = whole / 2
        return (min(max((x + half) / whole - box.width / 2, -most.0), most.0), min(max((y + half) / whole - box.height / 2, -most.1), most.1))
    }

    /// Row by row, from the left. What is pushed in from outside of the cell is ground.
    private static func colors(_ picture: ColorPicture, _ box: PixelRect, around off: (x: Int, y: Int), _ ground: PixelColor?) -> [PixelColor] {
        (0..<side * side).map { index in
            let (row, column) = (index / side, index % side), (left, top) = (box.x + off.x + column * box.width / side, box.y + off.y + row * box.height / side)
            let right = max(left + 1, box.x + off.x + (column + 1) * box.width / side), bottom = max(top + 1, box.y + off.y + (row + 1) * box.height / side)
            var sum = (0, 0, 0), count = 0
            for y in max(top, box.y)..<max(min(bottom, box.maxY), max(top, box.y)) {
                for x in max(left, box.x)..<max(min(right, box.maxX), max(left, box.x)) {
                    let pixel = picture.pixel(x, y)
                    sum = (sum.0 + Int(pixel[2]), sum.1 + Int(pixel[1]), sum.2 + Int(pixel[0]))
                    count += 1
                }
            }
            guard count > 0 else { return ground ?? picture.color(box.x, box.y) }
            return PixelColor(red: sum.0 / count, green: sum.1 / count, blue: sum.2 / count)
        }
    }

    /// The color around the edge, where a thing hardly ever reaches. If that has many, the one that is there most.
    private static func ground(_ colors: [PixelColor]) -> PixelColor {
        let edge = (0..<side).flatMap { [colors[$0], colors[(side - 1) * side + $0], colors[$0 * side], colors[$0 * side + side - 1]] }
        let middle = most(edge)
        return middle.share * 10 >= edge.count * 5 ? middle.color : most(colors).color
    }

    private static func most(_ colors: [PixelColor]) -> (color: PixelColor, share: Int) {
        var counts: [Int: [PixelColor]] = [:]
        for color in colors { counts[(color.red >> 5) << 6 | (color.green >> 5) << 3 | color.blue >> 5, default: []].append(color) }
        guard let first = counts.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.value.first(where: { _ in true }) else { return (.init(red: 0, green: 0, blue: 0), 0) }
        // The bins cut a color in two now and then.
        let near = colors.filter { $0.distance(to: first) < 60 }
        let sum = near.reduce((0, 0, 0)) { ($0.0 + $1.red, $0.1 + $1.green, $0.2 + $1.blue) }
        return (PixelColor(red: sum.0 / near.count, green: sum.1 / near.count, blue: sum.2 / near.count), near.count)
    }

    private static func meanInk(_ points: [Int16], _ ink: Int) -> PixelColor? {
        guard ink > 0 else { return nil }
        var sum = (0, 0, 0)
        for index in stride(from: 0, to: points.count, by: 4) where points[index + 3] == 1 {
            sum = (sum.0 + Int(points[index]), sum.1 + Int(points[index + 1]), sum.2 + Int(points[index + 2]))
        }
        return PixelColor(red: sum.0 / ink, green: sum.1 / ink, blue: sum.2 / ink)
    }

    /// How different what stands there is, from 0 for the same to 1 for something else. The shape counts most: a digit that somebody has typed has another color than those that
    /// were there, and is the same digit.
    func difference(to other: CellLook) -> Double {
        // Nearly nothing on both.
        guard max(ink, other.ink) >= Self.least else { return 0 }
        // A white letter on gray has nothing that an empty white cell could not have on another ground. But one is empty and the other is not.
        if min(ink, other.ink) < Self.least { return (ink > other.ink ? self : other).standing }
        let asItIs = difference(points, other.points, other)
        guard asItIs > Self.sameThing, shift != other.shift else { return asItIs }
        return min(asItIs, difference(centered, other.centered, other) + isElsewhere(than: other), 1)
    }

    private static let least = 6, sameThing = 0.02

    /// How clearly something stands out from its own ground, from 0 to 1.
    private var standing: Double {
        let sum = stride(from: 0, to: points.count, by: 4).reduce(0.0) { sum, index in
            guard points[index + 3] == 1 else { return sum }
            let far = SIMD3(Int(points[index]), Int(points[index + 1]), Int(points[index + 2])) &- ground.simd
            return sum + min(Double(far.size) / Self.full, 1)
        }
        return min(sum / Double(max(ink, Self.least)), 1)
    }

    private func difference(_ points: [Int16], _ others: [Int16], _ other: CellLook) -> Double {
        let room = Double(max(ink, other.ink, Self.least))
        return points.withUnsafeBufferPointer { one in
            others.withUnsafeBufferPointer { two in
                let asItIs = sum(one, two, other, shift: SIMD3(0, 0, 0)) / room
                guard asItIs > Self.sameColor, min(ink, other.ink) >= Self.least else { return min(asItIs, 1) }
                let shift = other.inkColor.simd &- inkColor.simd, color = Double(shift.size) / Self.full
                return min(asItIs, sum(one, two, other, shift: shift) / room + min(color, 1) * Self.colorWeight, 1)
            }
        }
    }

    /// A piece that is still on its way is not there yet.
    private func isElsewhere(than other: CellLook) -> Double { max(0, max(abs(shift.x - other.shift.x), abs(shift.y - other.shift.y)) - 0.06) * 4 }

    /// Below this nobody asks whether it is only another color. From this on two colors have nothing in common.
    private static let sameColor = 0.1, full = 300.0

    private func sum(_ one: UnsafeBufferPointer<Int16>, _ two: UnsafeBufferPointer<Int16>, _ other: CellLook, shift: SIMD3<Int>) -> Double {
        let ground = other.ground.simd &- self.ground.simd
        var sum = 0.0
        for index in stride(from: 0, to: one.count, by: 4) where one[index + 3] == 1 || two[index + 3] == 1 {
            let moved = one[index + 3] == 1 ? shift : SIMD3(0, 0, 0)
            let far = SIMD3(Int(two[index]) - Int(one[index]), Int(two[index + 1]) - Int(one[index + 1]), Int(two[index + 2]) - Int(one[index + 2])) &- moved
            sum += min(Double(Self.least(far, ground)) / Self.full, 1)
        }
        return sum
    }

    /// On another ground a point keeps its color where the thing covers it, has the other ground where it does not, and is something between the two along its edge. So
    /// what counts is how far it is from all of these.
    private static func least(_ far: SIMD3<Int>, _ ground: SIMD3<Int>) -> Int {
        guard ground.size > 12 else { return far.size }
        return (0...4).reduce(Int.max) { min($0, (far &- (ground &* SIMD3(repeating: $1)) / 4).size) }
    }

    /// The same for the ground, from 0 to 1.
    func groundDifference(to other: CellLook) -> Double { min(Double(ground.distance(to: other.ground)) / 220, 1) }
}

private extension PixelColor {
    var simd: SIMD3<Int> { SIMD3(red, green, blue) }
}

private extension SIMD3<Int> {
    /// All three colors together.
    var size: Int { abs(x) + abs(y) + abs(z) }
}
