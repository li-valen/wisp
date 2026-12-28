import AppKit
import WispMath

/// The type of a board of text in one of its sizes: words in the serif of titles and notes, and code in a type of one width.
struct TextFaces: @unchecked Sendable {  // fonts never change after they are made
    private static let leading: CGFloat = 1.32
    private static let headingSize: CGFloat = 1.14

    /// The size of the words, in points. Everything else is measured in it.
    let em: CGFloat
    let words: MathTypeface
    let bold: MathTypeface
    let heading: MathTypeface
    let code: MathTypeface
    let boldFont: CTFont
    let codeFont: CTFont
    /// Half the height of a small letter. The middle of a dot is there.
    let halfLetter: CGFloat

    private init(em: CGFloat, code codeSize: CGFloat) {
        func serif(_ size: CGFloat, _ weight: NSFont.Weight) -> CTFont {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        func face(_ font: CTFont, _ size: CGFloat) -> MathTypeface { MathTypeface(font: font, rowHeight: (size * Self.leading * 2).rounded() / 2) }
        self.em = em
        boldFont = serif(em, .bold)
        codeFont = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)
        words = face(serif(em, .regular), em)
        bold = face(boldFont, em)
        heading = face(serif(em * Self.headingSize, .bold), em * Self.headingSize)
        code = face(codeFont, codeSize * 1.06)
        halfLetter = CTFontGetXHeight(words.font) / 2
    }

    /// The largest first. Every step moves all that is on the board, so there are few.
    static let sizes = [TextFaces(em: 16, code: 13), TextFaces(em: 13.5, code: 12), smallest]
    /// Smaller ones cannot be read. A longer text goes on on another board.
    static let smallest = TextFaces(em: 11, code: 11)

    /// For a board that opens on a smaller display than it was written on, where nothing may be left out.
    static func tiny(_ step: Int) -> TextFaces {
        let size = smallest.em * pow(0.85, CGFloat(step))
        return TextFaces(em: size, code: size)
    }
}
