import CoreGraphics
import SwiftUI
import WispCanvas

/// The paper of a film: without the round corners and the line of a sheet on the screen, and of one color.
///
/// On the screen a little light falls over the paper. A video rounds brightness and hue to whole numbers, and on such a quiet surface each step is
/// seen as the side of a stripe. So the film has the color that the sheet has in its middle, all over.
enum FilmPaper {
    /// A color whose hue is a whole number in a video, so that no player makes another one of it.
    static let color = InkColor(0xFFF1E2)
    /// The line around the sheet lies within this many points of its side.
    private static let edge: CGFloat = 1.5
    private static let bytesPerPixel = 4
    /// How finely the fall of light is followed.
    private static let steps = 256

    /// Turns the sheet in a context from `FilmFrames` into the paper of the film. `size` is that of the sheet in points, and `frame` that of the film.
    static func lay(in context: CGContext, size: CGSize, frame: CGSize, scale: CGFloat) {
        even(context, size: size, scale: scale)
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous).inset(by: edge)
        context.saveGState()
        // A soft side would be rounded to a color of its own.
        context.setShouldAntialias(false)
        context.addRect(CGRect(origin: .zero, size: frame).insetBy(dx: -1, dy: -1))
        context.addPath(sheet.path(in: CGRect(origin: .zero, size: size)).cgPath)
        context.setFillColor(color.cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    /// Takes the fall of light away. What is written on the paper changes as much as the paper around it, which nobody sees.
    private static func even(_ context: CGContext, size: CGSize, scale: CGFloat) {
        guard let data = context.data else { return }
        let places = (0 ... steps).map { Place(part: Float($0) / Float(steps)) }
        let reach = Float(size.width * size.width + size.height * size.height) * Float(scale) / Float(steps)
        let (across, down) = (Float(size.width) / reach, Float(size.height) / reach)
        for y in 0 ..< context.height {
            let row = data.advanced(by: y * context.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0 ..< context.width {
                let place = places[min(steps, Int((Float(x) + 0.5) * across + (Float(y) + 0.5) * down))]
                let pixel = row + x * bytesPerPixel
                let evened = place.evened(SIMD3(Float(pixel[0]), Float(pixel[1]), Float(pixel[2])))
                (pixel[0], pixel[1], pixel[2]) = (UInt8(evened[0]), UInt8(evened[1]), UInt8(evened[2]))
            }
        }
    }

    /// A part of the way from the light corner to the other one. Blue, green and red, from 0 to 255.
    private struct Place {
        /// Rounding may have moved a pixel of the paper this far.
        private static let slack = SIMD3<Float>(repeating: 1.5)
        private static let film = bytes(color)

        private let sheet: SIMD3<Float>
        private let factor: SIMD3<Float>

        init(part: Float) {
            let (from, to) = (Self.bytes(CanvasTheme.light.paper), Self.bytes(CanvasTheme.light.paperShade))
            sheet = from + (to - from) * part
            factor = Self.film / sheet
        }

        func evened(_ color: SIMD3<Float>) -> SIMD3<Float> {
            let away = color - sheet
            if all(away .<= Self.slack), all(away .>= -Self.slack) { return Self.film }
            return (color * factor).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255)).rounded(.toNearestOrEven)
        }

        private static func bytes(_ color: InkColor) -> SIMD3<Float> {
            (SIMD3(Float(color.blue), Float(color.green), Float(color.red)) * 255).rounded(.toNearestOrEven)
        }
    }
}
