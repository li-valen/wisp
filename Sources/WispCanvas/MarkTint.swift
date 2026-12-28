import CoreGraphics
import Foundation

/// The color of a mark: Wisp's coral, or cream or plum where the screen itself is red or orange.
public struct MarkTint: Equatable, Sendable {
    public let ink: InkColor
    /// On a label of that color.
    public let words: InkColor

    /// Deeper than the ember's, so that a thin line and white words on it stand out on white.
    public static let coral = MarkTint(ink: CanvasTheme.markCoral, words: InkColor(0xFFFFFF))
    public static let cream = MarkTint(ink: CanvasTheme.brandCream, words: CanvasTheme.brandPlum)
    public static let plum = MarkTint(ink: CanvasTheme.brandPlum, words: CanvasTheme.brandCream)

    /// Colors nearer than this cannot be told apart in a thin line.
    private static let lost = 0.165
    /// So much of a line may be lost. The rest shows where it goes.
    private static let loss = 0.22
    private static let leastContrast = 2.4

    /// For a line over these colors, and for a label on them. Dark ink on red looks like dirt, so plum is only for where cream is lost as well.
    static func on(_ grounds: [InkColor]) -> MarkTint {
        guard isCoralLost(on: grounds) else { return coral }
        return share(of: grounds) { $0.contrast(with: cream.ink) < leastContrast } > loss ? plum : cream
    }

    /// See-through, for a highlighter or an area. Nil on red or orange, where it would only make things gray. On a dark screen the same share
    /// of coral is hardly seen.
    static func wash(on grounds: [InkColor], strength: Double) -> InkColor? {
        guard !isCoralLost(on: grounds) else { return nil }
        return coral.ink.opacity(share(of: grounds, isDark) > 0.5 ? strength * 1.35 : strength)
    }

    private static func isCoralLost(on grounds: [InkColor]) -> Bool { share(of: grounds) { coral.ink.distance(to: $0) < lost } > loss }
    /// Words on it are probably light.
    private static func isDark(_ ground: InkColor) -> Bool { ground.contrast(with: InkColor(0xFFFFFF)) > ground.contrast(with: InkColor(0)) }

    private static func share(of grounds: [InkColor], _ isMeant: (InkColor) -> Bool) -> Double {
        grounds.isEmpty ? 0 : Double(grounds.count(where: isMeant)) / Double(grounds.count)
    }
}

public extension ScreenTexture {
    /// The color that can be seen in a small ring around a place, in points from the top left corner.
    func tint(around place: CGPoint) -> MarkTint { MarkTint.on(colors(in: CGRect(center: place, size: CGSize(width: 32, height: 32)))) }
}

extension InkColor {
    /// How different two colors look, in Oklab: 0 is the same, 1 is black and white.
    func distance(to other: InkColor) -> Double {
        let (first, second) = (oklab, other.oklab)
        return zip(first, second).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()
    }

    private var oklab: [Double] {
        func linear(_ value: Double) -> Double { value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let l = cbrt(0.412_221_470_8 * r + 0.536_332_536_3 * g + 0.051_445_994_5 * b)
        let m = cbrt(0.211_903_498_2 * r + 0.680_699_545_1 * g + 0.107_396_956_6 * b)
        let s = cbrt(0.088_302_461_9 * r + 0.281_718_837_6 * g + 0.629_978_700_5 * b)
        return [
            0.210_454_255_3 * l + 0.793_617_785 * m - 0.004_072_046_8 * s, 1.977_998_495_1 * l - 2.428_592_205 * m + 0.450_593_709_9 * s,
            0.025_904_037_1 * l + 0.782_771_766_2 * m - 0.808_675_766 * s,
        ]
    }
}
