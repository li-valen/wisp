import AppKit
import ImageIO
import UniformTypeIdentifiers
import WispCanvas
import WispCore

/// A board on its paper, ready to be drawn into a file.
struct BoardSheet: Sendable {
    /// As it is read, for the name of the file.
    let title: String
    let date: Date
    let laidOut: LaidOutSheet
    let paper: CGSize
}

/// Boards as pictures for other apps: the whole sheet on light paper, without buttons or a shadow. Works on any thread.
enum BoardExport {
    /// What the buttons above a board do.
    enum Way: Equatable, Sendable { case copy, png, pdf }

    enum Failure: LocalizedError {
        case noPicture, noClipboard, noFolder(String), notSaved(String)

        var errorDescription: String? {
            switch self {
            case .noPicture: "The picture could not be made."
            case .noClipboard: "The clipboard did not take it."
            case let .noFolder(reason): "The folder cannot be used. \(reason)"
            case let .notSaved(reason): "Not saved. \(reason)"
            }
        }
    }

    /// Pixels for each point, sharp in print and on any screen.
    static let scale: CGFloat = 3
    private static let pointsPerInch: CGFloat = 72
    private static let mostNumbers = 10_000

    // MARK: - Pictures

    /// The sheet with `scale` pixels for each point. The corners outside of the paper are clear.
    static func image(of laidOut: LaidOutSheet, on paper: CGSize, scale: CGFloat) throws -> CGImage {
        let (width, height) = (Int((paper.width * scale).rounded()), Int((paper.height * scale).rounded()))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failure.noPicture }
        context.interpolationQuality = .high
        context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: CGFloat(height)))
        laidOut.draw(in: context, on: paper)
        guard let image = context.makeImage() else { throw Failure.noPicture }
        return image
    }

    /// Says how many pixels a point has, so that other apps show the sheet in its own size.
    static func png(_ sheet: BoardSheet) throws -> Data {
        let image = try image(of: sheet.laidOut, on: sheet.paper, scale: scale)
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw Failure.noPicture }
        let density = pointsPerInch * scale
        CGImageDestinationAddImage(file, image, [kCGImagePropertyDPIWidth: density, kCGImagePropertyDPIHeight: density] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw Failure.noPicture }
        return data as Data
    }

    /// One page as large as the sheet. Words, math and ink stay outlines.
    static func pdf(_ sheet: BoardSheet) throws -> Data {
        let data = NSMutableData()
        var page = CGRect(origin: .zero, size: sheet.paper)
        let about = [kCGPDFContextTitle: sheet.title, kCGPDFContextCreator: "Wisp"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, about) else {
            throw Failure.noPicture
        }
        context.beginPDFPage(nil)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: page.height))
        sheet.laidOut.draw(in: context, on: sheet.paper)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    // MARK: - Where they go

    /// One thing in two forms. Apps take the first that they know, and the picture is what all of them know.
    static func copy(_ sheet: BoardSheet, to clipboard: NSPasteboard) throws {
        let item = NSPasteboardItem()
        guard item.setData(try png(sheet), forType: .png), item.setData(try pdf(sheet), forType: .pdf) else { throw Failure.noClipboard }
        clipboard.clearContents()
        guard clipboard.writeObjects([item]) else { throw Failure.noClipboard }
    }

    /// Writes a new file and never replaces one: the second of a name gets a number.
    @discardableResult
    static func save(_ sheet: BoardSheet, as way: Way, in folder: URL) throws -> URL {
        let (data, type) = way == .pdf ? (try pdf(sheet), "pdf") : (try png(sheet), "png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw Failure.noFolder(error.localizedDescription)
        }
        for number in 1 ... mostNumbers {
            let file = folder.appending(path: ShelfFile.name(title: sheet.title, date: sheet.date, type: type, number: number), directoryHint: .notDirectory)
            do {
                try data.write(to: file, options: .withoutOverwriting)
                return file
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                throw Failure.notSaved(error.localizedDescription)
            }
        }
        throw Failure.notSaved("There are too many files with this name.")
    }
}
