import LiveWatchCore

/// How something looks that a program is after: a color, and for a sample of the picture its size as well.
struct Look: Sendable {
    struct Size: Equatable, Sendable {
        let width: Int, height: Int
        /// How much of its box it fills.
        let fill: Double
    }

    /// Nil for a color that is only named.
    let color: PixelColor?
    let name: ColorName
    var size: Size?
    /// Whether Claude has written the color as numbers, without having seen it there: then anything of that name does if nothing else comes.
    var isGuess = false
    /// Yes or no for each of 32 x 32 x 32 colors, so that a pixel costs one look.
    let table: [Bool]

    private static let near = 48

    init(color: PixelColor, size: Size? = nil, isGuess: Bool = false) {
        (self.color, name, self.size, self.isGuess) = (color, ColorName(of: color), size, isGuess)
        table = Self.table { $0.distance(to: color) < Self.near }
    }

    init(name: ColorName) {
        (color, self.name) = (nil, name)
        table = Self.table { ColorName(of: $0) == name }
    }

    private static func table(_ fits: (PixelColor) -> Bool) -> [Bool] {
        (0..<32_768).map { fits(PixelColor(red: ($0 >> 10) * 8 + 4, green: ($0 >> 5 & 31) * 8 + 4, blue: ($0 & 31) * 8 + 4)) }
    }
}

/// The words for colors, wide enough for whatever somebody would call by them.
enum ColorName: String, CaseIterable, Sendable {
    case red, orange, yellow, green, cyan, blue, purple, pink, brown, white, gray, black

    init?(_ word: String) {
        let others: [String: ColorName] = ["grey": .gray, "violet": .purple, "teal": .cyan, "turquoise": .cyan, "magenta": .pink, "gold": .yellow, "lime": .green]
        let word = word.lowercased().split(separator: " ").last.map(String.init) ?? ""
        guard let name = ColorName(rawValue: word) ?? others[word] else { return nil }
        self = name
    }

    init(of color: PixelColor) {
        let most = max(color.red, color.green, color.blue), least = min(color.red, color.green, color.blue), spread = most - least
        if most < 50 { self = .black; return }
        if spread * 100 < most * 18 { self = most > 215 ? .white : .gray; return }
        self = Self.named(hue: Self.hue(of: color, most, Double(spread)), most)
    }

    private static func hue(of color: PixelColor, _ most: Int, _ spread: Double) -> Double {
        let hue = most == color.red ? Double(color.green - color.blue) / spread
            : most == color.green ? 2 + Double(color.blue - color.red) / spread : 4 + Double(color.red - color.green) / spread
        return hue < 0 ? hue * 60 + 360 : hue * 60
    }

    private static func named(hue: Double, _ brightness: Int) -> ColorName {
        switch hue {
        case ..<15: return .red
        case ..<42: return brightness < 150 ? .brown : .orange
        case ..<70: return .yellow
        case ..<170: return .green
        case ..<200: return .cyan
        case ..<255: return .blue
        case ..<290: return .purple
        case ..<340: return .pink
        default: return .red
        }
    }
}

/// Finds things and changes in pictures. Pure.
enum LookFinder {
    private static let step = 2
    /// Of a color without a size, in pixels. Less is a speck.
    private static let least = 150
    /// Cells for changes are this large.
    static let cell = 4

    private static func parts(_ picture: ColorPicture, _ look: Look, in area: PixelRect) -> [PicturePart] {
        guard let area = area.intersection(picture.frame) else { return [] }
        return look.table.withUnsafeBufferPointer { table in
            PartMask(area, step: step) { y, cells in
                var pixel = picture.pixel(area.x, y)
                for column in 0..<area.width / step {
                    cells[column] = table[Int(pixel[2] >> 3) << 10 | Int(pixel[1] >> 3) << 5 | Int(pixel[0] >> 3)]
                    pixel += 4 * step
                }
            }.parts()
        }
    }

    /// What is at that pixel: its color, and the part of that color which holds it, with a little play.
    static func sample(_ picture: ColorPicture, _ x: Int, _ y: Int, in area: PixelRect) -> Look? {
        guard picture.frame.contains(x: x, y: y) else { return nil }
        let look = Look(color: picture.color(x, y)), play = 3
        let part = parts(picture, look, in: area).filter { $0.box.padded(by: play).contains(x: x, y: y) }.min { $0.box.area < $1.box.area }
        guard let part else { return look }
        return Look(color: picture.color(x, y), size: Look.Size(width: part.box.width, height: part.box.height, fill: fill(of: part)))
    }

    private static func fill(of part: PicturePart) -> Double { Double(part.count * step * step) / Double(max(part.box.area, 1)) }

    /// The largest first.
    static func things(_ picture: ColorPicture, _ look: Look, in area: PixelRect) -> [PixelRect] {
        parts(picture, look, in: area).filter { part in
            guard let size = look.size else { return part.count * step * step >= least }
            let isNear = { (one: Int, other: Int) in abs(one - other) <= max(4, other * 3 / 10) }
            return isNear(part.box.width, size.width) && isNear(part.box.height, size.height) && abs(fill(of: part) - size.fill) < 0.25
        }.sorted { $0.count > $1.count }.map(\.box)
    }

    /// The parts that look different, by at least so much.
    static func changes(_ one: ColorPicture, _ other: ColorPicture, in area: PixelRect, by least: Int = 40) -> [PicturePart] {
        guard let area = area.intersection(one.frame) else { return [] }
        return PartMask(area, step: cell) { y, cells in
            var (first, second) = (one.pixel(area.x, y), other.pixel(area.x, y))
            for column in 0..<area.width / cell {
                cells[column] = PixelColor.distance(first, second) > least
                first += 4 * cell
                second += 4 * cell
            }
        }.parts()
    }

    /// Whether something there is more than noise.
    static func hasChanged(_ one: ColorPicture, _ other: ColorPicture, in area: PixelRect) -> Bool {
        changes(one, other, in: area).contains { $0.count >= 3 }
    }

    /// In a list the whole row changes when something gets free, and its middle is no button. A part of it that is filled with a color of its own is one.
    static func button(_ one: ColorPicture, _ other: ColorPicture, in change: PixelRect) -> PixelRect? {
        let (strong, smallest) = (150, 300)
        return changes(one, other, in: change, by: strong).filter { part in
            part.box.area > smallest && part.box.area * 3 < change.area && part.count * cell * cell * 10 > part.box.area * 7
        }.max { $0.count < $1.count }?.box
    }

    /// The largest place that looks different, with all that lies close around it. Nil if it is only a speck.
    static func largestChange(_ one: ColorPicture, _ other: ColorPicture, in area: PixelRect) -> PixelRect? {
        let (gap, smallest) = (8, 300)
        var joined: [PixelRect] = []
        for part in changes(one, other, in: area, by: 24) where part.count >= 3 {
            var box = part.box
            while let index = joined.firstIndex(where: { $0.padded(by: gap).intersection(box) != nil }) { box = box.union(joined.remove(at: index)) }
            joined.append(box)
        }
        return joined.filter { $0.area > smallest }.max { $0.area < $1.area }
    }
}
