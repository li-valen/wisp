import SwiftUI

extension Shots {
    /// Eight pictures: every kind of board, and marks on a screen.
    private static let best = [
        ["flow-light", "cycle-dark", "timeline-light", "marks-dark"], ["dense-dark", "tree-light", "compare-dark", "bars-focus-light"],
    ]

    /// Two columns of pictures that are already in the folder.
    func contact(at file: URL) throws {
        let columns = try Self.best.map { try $0.map { try read($0) } }
        let (width, gap) = (CGFloat(760), CGFloat(18))
        let sheet = HStack(alignment: .top, spacing: gap) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, images in
                VStack(spacing: gap) {
                    ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                        Image(decorative: image, scale: 1).resizable().interpolation(.high)
                            .frame(width: width, height: width * CGFloat(image.height) / CGFloat(image.width))
                    }
                }
            }
        }
        let picture = try Self.image(of: sheet.padding(gap * 1.5).background(Color(white: 0.62)), "contact")
        try Self.write(picture, as: file.deletingPathExtension().lastPathComponent, to: file.deletingLastPathComponent())
    }
}
