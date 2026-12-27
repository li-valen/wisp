import CoreGraphics
import Foundation

/// A flat color, kept as numbers so that it can be compared, mixed and checked for contrast.
public struct MathTint: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let black = MathTint(0)

    public init(_ hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Any color, or black for a pattern.
    public init(_ color: CGColor) {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let parts = color.converted(to: space, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0]
        self.init(red: Double(parts[0]), green: Double(parts[1]), blue: Double(parts[2]))
    }

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    func mixed(with other: MathTint, _ part: Double) -> MathTint {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return MathTint(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    /// The WCAG contrast ratio, from 1 to 21.
    func contrast(with other: MathTint) -> Double {
        let (light, dark) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (light + 0.05) / (dark + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
