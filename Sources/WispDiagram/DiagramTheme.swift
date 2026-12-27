import CoreGraphics

/// A flat color. Kept as numbers so that mixing and contrast are plain arithmetic.
public struct DiagramTint: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(_ hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    func mixed(with other: DiagramTint, _ part: Double) -> DiagramTint {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return DiagramTint(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    /// The WCAG contrast ratio, from 1 to 21.
    func contrast(with other: DiagramTint) -> Double {
        let (light, dark) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (light + 0.05) / (dark + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// The colors of a diagram. Those here are Signal's: flat, with one coral thing at a time. Weights and distances are in
/// `DiagramMetrics`, and everything that is drawn is in `DiagramPainter`.
public struct DiagramTheme: Equatable, Sendable {
    public let paper: DiagramTint
    /// Lines and labels.
    public let ink: DiagramTint
    /// The block of the object the voice is on, and maps that must exist.
    public let accent: DiagramTint
    /// The accent, strong enough to be read on the paper.
    public let accentText: DiagramTint
    public let onAccent: DiagramTint
    /// The flat tile in a face that commutes, and the sign on it.
    public let tile: DiagramTint
    public let sign: DiagramTint
    public let onSign: DiagramTint

    public init(
        paper: DiagramTint, ink: DiagramTint, accent: DiagramTint, accentText: DiagramTint, onAccent: DiagramTint,
        tile: DiagramTint, sign: DiagramTint, onSign: DiagramTint
    ) {
        self.paper = paper
        self.ink = ink
        self.accent = accent
        self.accentText = accentText
        self.onAccent = onAccent
        self.tile = tile
        self.sign = sign
        self.onSign = onSign
    }

    private static let coral = DiagramTint(0xFF6B4A)
    private static let cream = DiagramTint(0xFFF4E8)
    private static let plum = DiagramTint(0x2A1A2E)
    private static let sage = DiagramTint(0x8FBF9F)

    public static let light = DiagramTheme(
        paper: cream, ink: plum, accent: coral, accentText: DiagramTint(0xC23B1C), onAccent: plum, tile: DiagramTint(0xD9E2CF),
        sign: sage, onSign: plum
    )
    /// A mix of plum and sage would be gray, so the tile has a green of its own.
    public static let dark = DiagramTheme(
        paper: plum, ink: cream, accent: coral, accentText: coral, onAccent: plum, tile: DiagramTint(0x34483F), sign: sage,
        onSign: plum
    )

    /// How far things step back while the voice is on something else. Text stays legible.
    static let quietText = 0.36
    static let quietLine = 0.62
}
