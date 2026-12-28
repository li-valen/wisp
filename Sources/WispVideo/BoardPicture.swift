import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WispCanvas
import WispVisuals

/// Any board or stage as a still picture for other apps: the whole sheet on its light paper, with clear corners. Works on any thread.
public struct BoardPicture: Sendable {
    public enum Form: String, Sendable {
        case png
        /// Words, math and ink stay outlines, sharp at any size.
        case pdf
    }

    /// Pixels for one point, sharp in print and on any screen.
    public static let scale: CGFloat = 3
    private static let pointsPerInch: CGFloat = 72
    private static let mostPixels: CGFloat = 16_000

    private let board: LaidOutVisual
    private let paper: CGSize
    private let title: String
    private let moment: Double?

    /// - Parameters:
    ///   - paper: The sheet on the screen, which can be larger than what is on it.
    ///   - title: For the name of the file, as it is read.
    ///   - moment: A time of its play, when it is paused there. Nil is the finished picture.
    public init(_ board: LaidOutVisual, on paper: CGSize? = nil, title: String, at moment: Double? = nil) {
        (self.board, self.paper, self.title, self.moment) = (board, paper ?? board.size, title, moment)
    }

    public func image(scale: CGFloat = Self.scale) throws -> CGImage {
        let (width, height) = ((paper.width * scale).rounded(), (paper.height * scale).rounded())
        let sides = 1 ... Self.mostPixels
        guard sides.contains(width), sides.contains(height), let context = FilmFrames.context(width: Int(width), height: Int(height)) else {
            throw SaveProblem.noPicture
        }
        context.interpolationQuality = .high
        context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: height))
        draw(in: context)
        guard let image = context.makeImage() else { throw SaveProblem.noPicture }
        return image
    }

    public func data(as form: Form) throws -> Data { form == .png ? try png() : try pdf() }

    /// Under its title in the folder, next to files of the same name.
    @discardableResult
    public func save(as form: Form, in folder: SaveFolder) throws -> URL { try folder.save(try data(as: form), title: title, type: form.rawValue) }

    // MARK: - Drawing

    private func draw(in context: CGContext) {
        guard let moment, let moving = board.picture else { return board.draw(in: context, on: paper) }
        if case let .stage(scene) = board {
            // Without the layers of a film, which are pixels and would be blurred on a page.
            scene.drawPaper(in: context)
            scene.marks(at: moment).forEach { $0.draw(in: context) }
        } else {
            moving.drawSheet(in: context, at: moment, displayScale: Self.scale)
        }
    }

    private func png() throws -> Data {
        let (image, data) = (try image(), NSMutableData())
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw SaveProblem.noPicture }
        // How many pixels a point has, so that other apps show the sheet in its own size.
        let density = Self.pointsPerInch * Self.scale
        CGImageDestinationAddImage(file, image, [kCGImagePropertyDPIWidth: density, kCGImagePropertyDPIHeight: density] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw SaveProblem.noPicture }
        return data as Data
    }

    private func pdf() throws -> Data {
        let data = NSMutableData()
        var page = CGRect(origin: .zero, size: paper)
        let about = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Wisp"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, about) else {
            throw SaveProblem.noPicture
        }
        context.beginPDFPage(nil)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: page.height))
        draw(in: context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
