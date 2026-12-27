import CoreGraphics
import WispMath
import os

/// One line of a board of text as type, with its top left corner at zero.
struct SetTextLine: Sendable {
    typealias Words = LaidOutMathBoard.Words

    let words: [Words]
    /// The number of a step.
    let sign: Words?
    /// The middle of the dot in front of a point.
    let dot: CGPoint?
    let size: CGSize
    /// How tall one row of it is.
    let rowHeight: CGFloat
}

/// Sets lines of text. A board is laid out again for every line that arrives, so what was set once is kept.
enum TextSetter {
    /// In em. The numbers of all steps have the same room, so that nothing moves when the tenth one comes.
    private static let indent: CGFloat = 1.75
    private static let dotLeft: CGFloat = 0.6
    /// How much further in a line of code goes on, in points.
    private static let hanging: CGFloat = 20

    private struct Key: Hashable {
        let line: TextLine
        let em: CGFloat
        let width: CGFloat
    }

    private static let mostKept = 600
    private static let known = OSAllocatedUnfairLock(initialState: [Key: SetTextLine]())

    static func set(_ line: TextLine, _ faces: TextFaces, width: CGFloat) -> SetTextLine {
        let key = Key(line: line, em: faces.em, width: width)
        if let line = known.withLock({ $0[key] }) { return line }
        let new = made(line, faces, width)
        known.withLock { known in
            if known.count >= mostKept { known.removeAll(keepingCapacity: true) }
            known[key] = new
        }
        return new
    }

    private static func made(_ line: TextLine, _ faces: TextFaces, _ width: CGFloat) -> SetTextLine {
        switch line.kind {
        case .code: return code(line.text, faces, width)
        case .heading: return SetTextLine([words(line.text, faces, faces.heading, width)], rowHeight: faces.heading.rowHeight)
        case .paragraph: return SetTextLine([words(line.text, faces, faces.words, width)], rowHeight: faces.words.rowHeight)
        case .point, .step:
            let left = indent * faces.em
            let block = block(line.text, faces, faces.words, width - left)
            let words = SetTextLine.Words(text: LabelText(block), corner: CGPoint(x: left, y: 0), scale: 1)
            guard case let .step(number) = line.kind else {
                let middle = CGPoint(x: dotLeft * faces.em, y: block.baseline - faces.halfLetter)
                return SetTextLine([words], dot: middle, rowHeight: faces.words.rowHeight)
            }
            // Tall math in the first row pushes its words down, and the number stands beside them.
            let sign = MathText.block(String(number), faces.bold, width: .infinity)
            let corner = CGPoint(x: 0, y: block.baseline - sign.baseline)
            return SetTextLine([words], sign: .init(text: LabelText(sign), corner: corner, scale: 1), rowHeight: faces.words.rowHeight)
        }
    }

    private static func code(_ text: String, _ faces: TextFaces, _ width: CGFloat) -> SetTextLine {
        let (inset, row) = (TextPageLayout.codeInset, faces.code.rowHeight)
        let room = width - inset * 2
        // An empty line between two parts of a program has no type at all.
        guard !text.isEmpty else { return SetTextLine([], size: CGSize(width: 0, height: row), rowHeight: row) }
        let (first, rest) = StyledText.code(text, faces.code, width: room, hanging: hanging)
        let words = [(first, CGPoint(x: inset, y: 0))] + (rest.map { [($0, CGPoint(x: inset + hanging, y: first.size.height))] } ?? [])
        return SetTextLine(words.map { .init(text: LabelText($0), corner: $1, scale: 1) }, rowHeight: row)
    }

    private static func words(_ text: String, _ faces: TextFaces, _ face: MathTypeface, _ width: CGFloat) -> SetTextLine.Words {
        .init(text: LabelText(block(text, faces, face, width)), corner: .zero, scale: 1)
    }

    private static func block(_ text: String, _ faces: TextFaces, _ face: MathTypeface, _ width: CGFloat) -> MathTextBlock {
        StyledText.block(text, face, bold: faces.boldFont, code: faces.codeFont, width: width)
    }
}

private extension SetTextLine {
    init(_ words: [Words], sign: Words? = nil, dot: CGPoint? = nil, size: CGSize? = nil, rowHeight: CGFloat) {
        let all = words.reduce(CGRect.zero) { $0.union($1.frame) }
        self.init(words: words, sign: sign, dot: dot, size: size ?? all.size, rowHeight: rowHeight)
    }
}
