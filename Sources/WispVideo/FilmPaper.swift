import CoreGraphics
import SwiftUI
import WispCanvas

/// The paper of a film: without the round corners and the line of a sheet on the screen, and in tones that a video can hold.
enum FilmPaper {
    /// The line around the sheet lies within this many points of its side.
    private static let edge: CGFloat = 1.5
    /// A video keeps brightness and hue apart, each in whole numbers. The paper goes through four hues from corner to corner, and on such a quiet
    /// surface these few steps are seen as stripes. So a film keeps one hue in the middle of them, and only its light falls.
    private static let hue = (blue: 121.0, red: 134.0)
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

    /// Gives the paper in a context from `FilmFrames` its tones, and what is written on it moves along with the paper around it.
    /// `size` is that of the sheet in points.
    static func tone(_ context: CGContext, size: CGSize, scale: CGFloat) {
        guard let data = context.data else { return }
        let (from, to) = (bytes(CanvasTheme.light.paper), bytes(CanvasTheme.light.paperShade))
        let steps = 256
        // How far the light has fallen, in so many steps from one corner to the other.
        let factors = (0 ... steps).map { step -> SIMD3<Float> in
            let paper = from + (to - from) * Float(step) / Float(steps)
            return held(paper) / paper
        }
        let reach = Float(size.width * size.width + size.height * size.height) * Float(scale) / Float(steps)
        let (across, down) = (Float(size.width) / reach, Float(size.height) / reach)
        for y in 0 ..< context.height {
            let row = data.advanced(by: y * context.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0 ..< context.width {
                let factor = factors[min(steps, Int((Float(x) + 0.5) * across + (Float(y) + 0.5) * down))]
                let pixel = row + x * bytesPerPixel
                // Blue, green, red.
                for channel in 0 ..< 3 { pixel[channel] = UInt8(max(0, min(255, (Float(pixel[channel]) * factor[channel]).rounded()))) }
            }
        }
    }

    private static func bytes(_ color: InkColor) -> SIMD3<Float> { SIMD3(Float(color.blue), Float(color.green), Float(color.red)) * 255 }

    /// The color as bright as this one, in the hue of the film. Brightness is a whole number in a video, too.
    private static func held(_ paper: SIMD3<Float>) -> SIMD3<Float> {
        let light = 0.0722 * paper[0] + 0.7152 * paper[1] + 0.2126 * paper[2]
        let (blue, red) = (Float(hue.blue - 128) * 255 / 224, Float(hue.red - 128) * 255 / 224)
        // No brighter than a full red allows.
        let whole = min(light, 255 - 1.5748 * red)
        return SIMD3(whole + 1.8556 * blue, whole - 0.1873 * blue - 0.4681 * red, whole + 1.5748 * red)
    }
}
