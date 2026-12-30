/// Colors that mean something of their own, as the green behind a letter that is in its place. Claude names them, and the name of a cell is what stands in it with that behind it.
struct BoardPaint: Equatable, Sendable {
    enum Shade: Equatable, Sendable { case exact(PixelColor), named(ColorName) }

    private static let far = 130
    let shades: [String: Shade]
    var isEmpty: Bool { shades.isEmpty }

    init(_ shades: [String: Shade] = [:]) { self.shades = shades }

    /// "#6aaa64", or the word for a color.
    static func shade(_ text: String) -> Shade? {
        if text.hasPrefix("#"), text.count == 7, let number = Int(text.dropFirst(), radix: 16) {
            return .exact(PixelColor(red: number >> 16, green: number >> 8 & 255, blue: number & 255))
        }
        return ColorName(text).map(Shade.named)
    }

    /// The name of the color that a cell has. The ground counts, and what covers much of it.
    func name(of look: CellLook) -> String? {
        let colors = [look.ground] + (look.ink * 4 > CellLook.side * CellLook.side ? [look.inkColor] : [])
        let near = shades.flatMap { name, shade in colors.map { (name: name, far: Self.distance($0, shade)) } }.min { ($0.far, $0.name) < ($1.far, $1.name) }
        return near.flatMap { $0.far < Self.far ? $0.name : nil }
    }

    private static func distance(_ color: PixelColor, _ shade: Shade) -> Int {
        switch shade {
        case let .exact(other): color.distance(to: other)
        case let .named(name): ColorName(of: color) == name ? 0 : .max
        }
    }

    /// A name cut into what stands there and the color behind it.
    func parts(of name: String) -> (text: String, shade: String?) {
        guard let shade = shades.keys.filter({ name.hasSuffix($0) }).max(by: { $0.count < $1.count }) else { return (name, nil) }
        return (String(name.dropLast(shade.count)), shade)
    }
}
