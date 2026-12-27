import CoreGraphics
import Foundation

/// A flat color, kept as numbers so that it can be compared.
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
}
