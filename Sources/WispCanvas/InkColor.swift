import CoreGraphics
import SwiftUI

/// An sRGB color as plain numbers, so it can be compared, checked for contrast and used on any thread.
public struct InkColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(_ hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    public var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }

    public func opacity(_ alpha: Double) -> InkColor { InkColor(red: red, green: green, blue: blue, alpha: alpha) }

    /// This color as it looks when laid over an opaque one.
    public func over(_ base: InkColor) -> InkColor {
        func mix(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
        return InkColor(red: mix(red, base.red), green: mix(green, base.green), blue: mix(blue, base.blue))
    }

    /// Partway to another color, and just as opaque.
    public func mixed(with other: InkColor, by part: Double) -> InkColor {
        other.opacity(part).over(self).opacity(alpha)
    }

    /// The WCAG contrast ratio of two opaque colors, from 1 to 21.
    public func contrast(with other: InkColor) -> Double {
        let (first, second) = (luminance, other.luminance)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
