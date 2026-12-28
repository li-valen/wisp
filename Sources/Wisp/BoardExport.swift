import CoreGraphics
import Foundation
import WispCore
import WispVideo
import WispVisuals

/// A board on its paper, ready to be drawn into a file.
struct BoardSheet: Sendable {
    /// As it is read, for the name of the file.
    let title: String
    let date: Date
    let laidOut: LaidOutVisual
    let paper: CGSize
    /// Where a play on it was paused. The picture then shows what is seen. Nil is the finished board.
    var moment: Double?

    var picture: BoardPicture { BoardPicture(laidOut, on: paper, title: title, at: moment) }
}

/// Boards as pictures for other apps: the whole sheet on light paper, without buttons or a shadow. Works on any thread.
enum BoardExport {
    /// The forms in which a board can leave Wisp. A copy is a picture for other apps, and LaTeX is text for a paper.
    enum Way: Equatable, Sendable { case copy, latex, png, pdf }

    enum Failure: LocalizedError {
        case noClipboard, noFolder(String), notSaved(String)

        var errorDescription: String? {
            switch self {
            case .noClipboard: "The clipboard did not take it."
            case let .noFolder(reason): "The folder cannot be used. \(reason)"
            case let .notSaved(reason): "Not saved. \(reason)"
            }
        }
    }

    private static let mostNumbers = 10_000

    // MARK: - Pictures

    /// The sheet with `scale` pixels for each point. The corners outside of the paper are clear.
    static func image(of laidOut: LaidOutVisual, on paper: CGSize, scale: CGFloat) throws -> CGImage {
        try BoardPicture(laidOut, on: paper, title: "").image(scale: scale)
    }

    static func png(_ sheet: BoardSheet) throws -> Data { try sheet.picture.data(as: .png) }

    /// One page as large as the sheet. Words, math and ink stay outlines.
    static func pdf(_ sheet: BoardSheet) throws -> Data { try sheet.picture.data(as: .pdf) }

    // MARK: - Where they go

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
