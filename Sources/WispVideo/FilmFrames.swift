import CoreGraphics
import SwiftUI
import WispCanvas
import WispVisuals

/// Draws the frames of one film. The paper and all that stays on it are drawn once, and each frame adds only what moves.
///
/// The paper of a film goes to all four sides. On the screen the sheet has round corners, and a film would show them black.
struct FilmFrames {
    /// What an encoder and a player can take.
    private static let sides: ClosedRange<CGFloat> = 2 ... 8192
    /// The line around the sheet lies within this many points of its side.
    private static let edge: CGFloat = 1.5

    /// In pixels, and even, or H.264 cannot store them.
    let width: Int, height: Int

    private let picture: any MovingPicture
    private let scale: CGFloat
    private let hasCaptions: Bool
    private let base: CGImage
    private let traces: InkStill?
    /// The whole finished picture, for the moment in which it gives way to the first one of the play.
    private let finished: CGImage

    init(_ picture: any MovingPicture, scale: CGFloat, hasCaptions: Bool) throws {
        func pixels(_ points: CGFloat) -> CGFloat { (points * scale / 2).rounded(.up) * 2 }
        let (width, height) = (pixels(picture.size.width), pixels(picture.size.height))
        guard Self.sides.contains(width), Self.sides.contains(height), let context = Self.context(width: Int(width), height: Int(height)) else {
            throw SaveProblem.noPicture
        }
        (self.picture, self.scale, self.hasCaptions, self.width, self.height) = (picture, scale, hasCaptions, Int(width), Int(height))
        context.concatenate(Self.upright(scale, height: height))
        picture.drawPaper(in: context)
        Self.widenPaper(of: picture.size, to: CGSize(width: width / scale, height: height / scale), in: context)
        picture.back(displayScale: scale)?.draw(in: context)
        guard let base = context.makeImage() else { throw SaveProblem.noPicture }
        picture.draw(in: context, at: picture.length)
        guard let finished = context.makeImage() else { throw SaveProblem.noPicture }
        (self.base, self.finished, traces) = (base, finished, picture.traces(displayScale: scale))
    }

    /// Room for one picture, in the form that Core Graphics and the encoder both know.
    static func context(width: Int, height: Int, data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(
                data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: $0,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
        }
    }

    /// Fills the whole context, which has the size of the film.
    func draw(_ moment: FilmMoment, in context: CGContext) {
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        context.saveGState()
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(moment.finished >= 1 ? finished : base, in: whole)
        context.restoreGState()
        guard moment.finished < 1 else { return }

        context.saveGState()
        context.concatenate(Self.upright(scale, height: CGFloat(height)))
        if let focus = moment.focus, let stage = picture as? StageScene {
            stage.highlight(focus.id, at: moment.time).forEach { $0.faded(focus.strength).draw(in: context) }
        }
        traces?.draw(in: context, strength: picture.traceStrength(at: moment.time))
        picture.draw(in: context, at: moment.time)
        if hasCaptions { picture.caption(at: moment.time).forEach { $0.draw(in: context) } }
        context.restoreGState()

        guard moment.finished > 0 else { return }
        context.saveGState()
        context.setAlpha(moment.finished)
        context.draw(finished, in: whole)
        context.restoreGState()
    }

    /// Points from the top left corner, with y pointing down.
    private static func upright(_ scale: CGFloat, height: CGFloat) -> CGAffineTransform {
        CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: height)
    }

    /// Lets the light on the paper go on over its line and its corners.
    private static func widenPaper(of size: CGSize, to frame: CGSize, in context: CGContext) {
        let theme = CanvasTheme.light
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous).inset(by: edge)
        guard let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [theme.paper.cgColor, theme.paperShade.cgColor] as CFArray, locations: nil)
        else { return }
        context.saveGState()
        context.addRect(CGRect(origin: .zero, size: frame).insetBy(dx: -1, dy: -1))
        context.addPath(sheet.path(in: CGRect(origin: .zero, size: size)).cgPath)
        context.clip(using: .evenOdd)
        let sides: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        context.drawLinearGradient(light, start: .zero, end: CGPoint(x: size.width, y: size.height), options: sides)
        context.restoreGState()
    }
}
