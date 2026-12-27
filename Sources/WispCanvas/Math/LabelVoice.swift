import AppKit
import WispMath
import os

/// Which type a label with math is set in.
///
/// The engine sets what is in a shape in a sans. Next to the letters of a formula that reads as a second voice in one sentence,
/// so labels with math are in the serif that the engine uses for titles and notes, at the size and weight they would have had.
enum LabelVoice {
    /// On a board where some shapes hold math, all words in shapes end in this sign, which draws nothing. It tells `LabelText`
    /// to set them in the same type. It travels as part of the text, so the engine needs no change for it.
    private static let markScalar: Unicode.Scalar = "\u{2060}"
    private static let mark = Character(markScalar)
    /// The engine's own rule for a lead such as "1843: ".
    private static let longestLead = 14
    /// Titles are bold, and thin math would be the weakest part of them.
    private static let titleBoldness: CGFloat = 0.08
    /// A formula that is all there is in its line may be larger than one among words.
    private static let loneFormula: CGFloat = 1.15
    /// The engine sets rows this much taller than its font.
    private static let leading: CGFloat = 1.17

    static func isMarked(_ text: String) -> Bool { text.unicodeScalars.last == markScalar }
    /// Works on scalars, because the sign can join the letter before it.
    static func unmarked(_ text: String) -> String {
        guard text.unicodeScalars.contains(markScalar) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != markScalar }))
    }

    /// Marks every word that is not in a formula, because the engine also measures words one by one, to make a shape as wide as
    /// its longest one.
    private static func marked(_ text: String) -> String {
        let formulas = InlineMath.ranges(in: text)
        let marked = text.indices.map { index -> String in
            let isEnd = text[index] == " " && !formulas.contains { $0.contains(index) }
            return isEnd ? String(mark) + " " : String(text[index])
        }
        return marked.joined() + String(mark)
    }

    /// The board with all of its shapes in one type.
    static func united(_ board: Board) -> Board {
        let texts = board.nodes.map(\.text) + board.columns.flatMap(\.items)
        guard texts.contains(where: MathText.hasMath) else { return board }
        let nodes = board.nodes.reduce(board) { $0.applying(.node(id: $1.id, text: marked($1.text), kind: $1.kind)) }
        guard !board.columns.isEmpty else { return nodes }
        return Board(
            kind: board.kind, title: board.title, nodes: nodes.nodes, edges: board.edges, groups: board.groups, bars: board.bars, dots: board.dots,
            columns: board.columns.map { Board.Column(title: $0.title, items: $0.items.map(marked)) }, focusedID: board.focusedID
        )
    }

    // MARK: Type

    private static let serifs: [InkType: NSFont] = Dictionary(uniqueKeysWithValues: ([.mark] + NodeKind.allCases.map(InkType.node)).map { type in
        let font = type.font as NSFont
        return (type, font.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: font.pointSize) } ?? font)
    })

    private static func font(_ type: InkType) -> CTFont { serifs[type] ?? type.font }

    private static let rowHeights = OSAllocatedUnfairLock(initialState: [InkType: CGFloat]())

    /// In rows as tall as the engine makes them.
    static func rowHeight(of type: InkType) -> CGFloat {
        if let known = rowHeights.withLock({ $0[type] }) { return known }
        let height = EngineText("x", type: type, width: .greatestFiniteMagnitude).size.height
        rowHeights.withLock { $0[type] = height }
        return height
    }

    /// Half the height of a small letter.
    static func halfLetter(of type: InkType) -> CGFloat { CTFontGetXHeight(type.font) / 2 }

    /// The middle of the small letters in the engine's own rows, from the top.
    static func middle(of type: InkType) -> CGFloat {
        let height = rowHeight(of: type)
        return (height - height / leading) / 2 + CTFontGetAscent(type.font) - halfLetter(of: type)
    }

    /// As in the engine, a short lead with a digit in it stands on its own line in bold.
    static func paragraphs(of text: String, _ type: InkType) -> [MathText.Paragraph] {
        let isShape = if case .node = type { true } else { false }
        guard isShape, let colon = text.range(of: ": ") else { return [.init(text, face(type, for: text))] }
        let (lead, rest) = (String(text[..<colon.lowerBound]), String(text[colon.upperBound...]))
        guard lead.count <= longestLead, lead.contains(where: \.isNumber), !lead.contains("$"), !rest.isEmpty else {
            return [.init(text, face(type, for: text))]
        }
        return [.init(lead, MathTypeface(font: type.leadFont)), .init(rest, face(type, for: rest))]
    }

    private static func face(_ type: InkType, for text: String) -> MathTypeface {
        let isShape = if case .node = type { true } else { false }
        return MathTypeface(
            font: font(type), rowHeight: rowHeight(of: type), boldness: type == .title ? titleBoldness : nil,
            mathScale: isShape && MathText.isLoneFormula(text) ? loneFormula : 1
        )
    }
}
