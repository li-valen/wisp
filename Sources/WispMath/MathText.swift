import AppKit
import CoreText

/// Words with math between dollar signs, for node text, labels, notes and titles.
///
///     let label = MathText.block("If $T$ is onto", MathTypeface(font: font), width: 200, isBalanced: true)
///     label.draw(in: cg, at: corner, ink)          // y pointing down, as on screen
///
/// Core Text breaks the lines and treats each formula as one character, so words wrap as they do without math.
public enum MathText {
    /// Starts on a line of its own.
    public struct Paragraph: Hashable, Sendable {
        let text: String
        let face: MathTypeface

        public init(_ text: String, _ face: MathTypeface) {
            self.text = text
            self.face = face
        }
    }

    /// How much wider than asked a block may get for a formula or a word that does not fit, before the formula is made smaller
    /// and the word is broken.
    private static let widestStretch: CGFloat = 1.8

    public static func hasMath(_ text: String) -> Bool {
        guard text.contains("$") || text.contains(#"\("#) else { return false }
        return runs(in: text).contains { if case .math = $0 { true } else { false } }
    }

    /// Whether the text is one formula and nothing else.
    public static func isLoneFormula(_ text: String) -> Bool {
        let runs = runs(in: text)
        return if runs.count == 1, case .math = runs[0] { true } else { false }
    }

    /// The text as it is said or shown without math: "$T^2$ is zero" gives "T² is zero".
    public static func spoken(_ text: String) -> String {
        runs(in: text).map { run in
            switch run {
            case let .text(words): return words
            case let .math(latex): return PlainMath.text(latex)
            }
        }.joined()
    }

    /// Broken into lines no wider than `width`. With `mayStretch` they get wider for a formula or a word that needs more room.
    ///
    /// `isBalanced` finds the narrowest block with as many lines, which avoids a lone last word. A block that was measured
    /// that way breaks at the same places when it is made again at its own width.
    public static func block(_ text: String, _ face: MathTypeface, width: CGFloat, isBalanced: Bool = false, mayStretch: Bool = false) -> MathTextBlock {
        block([Paragraph(text, face)], width: width, isBalanced: isBalanced, mayStretch: mayStretch)
    }

    public static func block(_ paragraphs: [Paragraph], width: CGFloat, isBalanced: Bool = false, mayStretch: Bool = false) -> MathTextBlock {
        let width = min(max(width, 1), 100_000)
        let key = MathTextCache.Key(paragraphs: paragraphs, width: (width * 2).rounded(.up) / 2, isBalanced: isBalanced, mayStretch: mayStretch)
        if let known = MathTextCache.shared[key] { return known }
        let parts = paragraphs.map { MathTextParts(runs(in: $0.text), $0.face) }
        let widest = mayStretch ? parts.map(\.longest).max() ?? 0 : 0
        let room = max(key.width, min(widest, key.width * widestStretch))
        let block = MathTextBlock(parts.flatMap { MathTextSetter($0, width: room).lines(isBalanced: isBalanced) })
        MathTextCache.shared[key] = block
        return block
    }

    /// The parts of a label by the rule of `InlineMath`. Also reads `\(x\)` and `$$x$$`, and a formula that is never closed
    /// when it has a command in it, because nobody wants to see its backslashes.
    static func runs(in text: String) -> [LabelRun] {
        let text = text.replacing(#"\("#, with: "$").replacing(#"\)"#, with: "$")
            .replacing(#/\$\$(\S(?:[^$]*\S)?)\$\$/#) { "$\($0.output.1)$" }
        let start = InlineMath.ranges(in: text).last?.upperBound ?? text.startIndex
        guard let open = InlineMath.dollarSign(in: text.unicodeScalars[start...]) else { return InlineMath.runs(in: text) }
        let rest = String(text[text.index(after: open)...])
        guard rest.contains(#/^[^\s$][^$]*$/#), rest.contains(#/\\[A-Za-z]/#), LatexNesting.isSafe(rest) else { return InlineMath.runs(in: text) }
        return InlineMath.runs(in: String(text[..<open])) + [.math(rest)]
    }
}

/// Lines of words and math, ready to draw in any color.
public final class MathTextBlock: @unchecked Sendable {
    struct Line {
        struct Math {
            let layout: MathLayout
            let x: CGFloat
            let em: CGFloat
            let weight: CGFloat
        }

        let line: CTLine
        let width: CGFloat
        let math: [Math]
        let above: CGFloat
        let below: CGFloat
    }

    public let size: CGSize
    /// The baseline of the first line, from the top.
    public let baseline: CGFloat
    public var lineCount: Int { lines.count }
    /// The height of each line, from the top down.
    public var rowHeights: [CGFloat] { lines.map { $0.above + $0.below } }
    private let lines: [Line]

    init(_ lines: [Line]) {
        self.lines = lines
        size = CGSize(width: (lines.map(\.width).max() ?? 0).rounded(.up), height: lines.reduce(0) { $0 + $1.above + $1.below })
        baseline = lines.first?.above ?? 0
    }

    /// Draws from its top left corner in a context whose y axis points down, as on screen. `count` is how many lines.
    public func draw(in cg: CGContext, at corner: CGPoint, _ color: MathTint, isCentered: Bool = false, lines count: Int = .max) {
        var top = corner.y
        for line in lines.prefix(count) {
            let left = corner.x + (isCentered ? (size.width - line.width) / 2 : 0)
            cg.saveGState()
            cg.translateBy(x: left, y: top + line.above)
            cg.scaleBy(x: 1, y: -1)
            cg.textMatrix = .identity
            cg.setFillColor(color.cgColor)
            cg.textPosition = .zero
            CTLineDraw(line.line, cg)
            for math in line.math {
                cg.saveGState()
                cg.translateBy(x: math.x, y: 0)
                cg.scaleBy(x: math.em, y: math.em)
                math.layout.drawAsOne(in: cg, color, weight: math.weight)
                cg.restoreGState()
            }
            cg.restoreGState()
            top += line.above + line.below
        }
    }
}

/// Blocks by what they say and how wide they may be, for any thread.
private final class MathTextCache: @unchecked Sendable {
    struct Key: Hashable {
        let paragraphs: [MathText.Paragraph]
        let width: CGFloat
        let isBalanced: Bool
        let mayStretch: Bool
    }

    static let shared = MathTextCache()
    private static let limit = 2_000
    private let lock = NSLock()
    private var blocks: [Key: MathTextBlock] = [:]

    subscript(key: Key) -> MathTextBlock? {
        get { lock.withLock { blocks[key] } }
        set {
            lock.withLock {
                if blocks.count >= Self.limit { blocks = [:] }
                blocks[key] = newValue
            }
        }
    }
}
