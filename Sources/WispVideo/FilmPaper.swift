import CoreGraphics
import SwiftUI
import WispCanvas

/// The paper of a film: without the round corners and the line of a sheet on the screen, and in tones that a video can hold.
enum FilmPaper {
    /// The line around the sheet lies within this many points of its side.
    private static let edge: CGFloat = 1.5
    /// A video keeps brightness and hue apart, each in whole numbers. The paper goes through four hues from corner to corner, and on such a quiet
    /// surface these few steps are seen as stripes. So a film keeps one hue in the middle of them, and only its light falls.
    private static let hue = (blue: 120.0, red: 135.0)
    private static let bytesPerPixel = 4

    /// Lets the light on the paper go on over its line and its corners.
    static func widen(_ size: CGSize, to frame: CGSize, in context: CGContext) {
        let theme = CanvasTheme.light
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous).inset(by: edge)
        let colors = [theme.paper.cgColor, theme.paperShade.cgColor] as CFArray
        guard let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) else { return }
        context.saveGState()
        context.addRect(CGRect(origin: .zero, size: frame).insetBy(dx: -1, dy: -1))
        context.addPath(sheet.path(in: CGRect(origin: .zero, size: size)).cgPath)
        context.clip(using: .evenOdd)
        let sides: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        context.drawLinearGradient(light, start: .zero, end: CGPoint(x: size.width, y: size.height), options: sides)
        context.restoreGState()
    }

    /// Gives the paper in a context from `FilmFrames` its tones. What is written on it changes as much as the paper around it.
    /// `size` is that of the sheet in points.
    static func tone(_ context: CGContext, size: CGSize, scale: CGFloat) {
        guard let data = context.data else { return }
        let steps = 256
        let tones = (0 ... steps).map { Tone(fallen: Float($0) / Float(steps)) }
        // How far the light has fallen, in so many steps from one corner to the other.
        let reach = Float(size.width * size.width + size.height * size.height) * Float(scale) / Float(steps)
        let (across, down) = (Float(size.width) / reach, Float(size.height) / reach)
        for y in 0 ..< context.height {
            let row = data.advanced(by: y * context.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0 ..< context.width {
                let tone = tones[min(steps, Int((Float(x) + 0.5) * across + (Float(y) + 0.5) * down))]
                let pixel = row + x * bytesPerPixel
                let color = tone.applied(to: SIMD3(Float(pixel[0]), Float(pixel[1]), Float(pixel[2])))
                (pixel[0], pixel[1], pixel[2]) = (UInt8(color[0]), UInt8(color[1]), UInt8(color[2]))
            }
        }
    }

    /// The paper at one place, as a sheet on the screen has it and as a film has it. Blue, green and red, from 0 to 255.
    private struct Tone {
        /// Rounding may have moved a pixel of the paper this far.
        private static let slack = SIMD3<Float>(repeating: 1.5)

        let sheet: SIMD3<Float>
        let film: SIMD3<Float>
        let factor: SIMD3<Float>

        init(fallen: Float) {
            let (from, to) = (Self.bytes(CanvasTheme.light.paper), Self.bytes(CanvasTheme.light.paperShade))
            sheet = from + (to - from) * fallen
            film = Self.held(sheet)
            factor = film / sheet
        }

        func applied(to color: SIMD3<Float>) -> SIMD3<Float> {
            let away = color - sheet
            if all(away .<= Self.slack), all(away .>= -Self.slack) { return film }
            return (color * factor).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255)).rounded(.toNearestOrEven)
        }

        private static func bytes(_ color: InkColor) -> SIMD3<Float> { SIMD3(Float(color.blue), Float(color.green), Float(color.red)) * 255 }

        /// As bright as this color, in the hue of the film. A video counts brightness from 16 to 235 and hue around 128 (BT.709).
        private static func held(_ paper: SIMD3<Float>) -> SIMD3<Float> {
            let (blue, red) = (Float(hue.blue - 128) * 255 / 224, Float(hue.red - 128) * 255 / 224)
            // No brighter than a full red allows.
            let light = min(0.0722 * paper[0] + 0.7152 * paper[1] + 0.2126 * paper[2], 255 - 1.5748 * red)
            let whole = (light * 219 / 255).rounded(.down) * 255 / 219
            return SIMD3(whole + 1.8556 * blue, whole - 0.1873 * blue - 0.4681 * red, whole + 1.5748 * red).rounded(.toNearestOrEven)
        }
    }
}
