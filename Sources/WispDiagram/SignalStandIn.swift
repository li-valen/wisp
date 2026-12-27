import SwiftUI

// Stand-ins for what the canvas already has, with the same names, values and behavior. All internal. When these files move
// into WispCanvas, delete this one: nothing else has to change.

struct Tint: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    func mixed(with other: Tint, _ part: Double) -> Tint {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return Tint(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    /// The WCAG contrast ratio, from 1 to 21.
    func contrast(with other: Tint) -> Double {
        let (light, dark) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (light + 0.05) / (dark + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

struct CanvasTheme: Equatable, Sendable {
    let isDark: Bool
    let paper: Tint
    let ink: Tint

    static let coral = Tint(0xFF6B4A)
    static let cream = Tint(0xFFF4E8)
    static let plum = Tint(0x2A1A2E)
    static let sage = Tint(0x8FBF9F)
    static let ember = Tint(0xC23B1C)

    static let light = CanvasTheme(isDark: false, paper: cream, ink: plum)
    static let dark = CanvasTheme(isDark: true, paper: plum, ink: cream)

    static func matching(_ scheme: ColorScheme) -> CanvasTheme { scheme == .dark ? dark : light }

    static func text(on fill: Tint) -> Tint { fill.contrast(with: plum) >= fill.contrast(with: cream) ? plum : cream }
}

enum Ease {
    static func clamp(_ t: CGFloat) -> CGFloat { max(0, min(1, t)) }

    static func out(_ t: CGFloat) -> CGFloat { 1 - pow(1 - clamp(t), 4) }

    static func inOut(_ t: CGFloat) -> CGFloat {
        let t = clamp(t)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func overshoot(_ t: CGFloat) -> CGFloat {
        let u = clamp(t) - 1
        return 1 + 2.4 * u * u * u + 1.4 * u * u
    }

    static func span(_ t: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat { clamp((t - start) / (end - start)) }
}
