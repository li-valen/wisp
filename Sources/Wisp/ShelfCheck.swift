import Foundation
import WispCore

/// The part of the self-test that is about the shelf. It writes no file and touches neither the clipboard nor the user's boards.
enum ShelfCheck {
    private static let lines = [
        "@board math \"Sample\"", #"@math "\ker T = 0" "so $T$ is injective""#, #"@math "\begin{pmatrix} 1 & 0 \\ 0 & 1 \end{pmatrix} = I""#,
    ]

    /// Sends a board into a file and back, and makes the picture and the PDF of it.
    static func problems() -> [String] {
        let sample = ShelfEntry(title: "Sample", kind: "math", date: .now, lines: lines)
        do {
            let read = try ShelfEntry(json: try sample.json(), id: sample.id)
            guard read == sample, BoardLines.lines(of: read.board) == lines, read.matches("injective") else {
                return ["a sample board did not come back from its file"]
            }
            let (laidOut, paper) = BoardSizing.sheet(of: read.board, in: BoardRoom(on: BoardSizing.laptop))
            let sheet = BoardSheet(title: read.title, date: read.date, laidOut: laidOut, paper: paper)
            let isRight = try BoardExport.png(sheet).starts(with: Data([0x89, 0x50, 0x4E, 0x47])) && BoardExport.pdf(sheet).starts(with: Data("%PDF".utf8))
            return isRight ? [] : ["a sample board gave no picture or no PDF"]
        } catch {
            return ["a sample board could not be kept or saved: \(error.localizedDescription)"]
        }
    }
}
