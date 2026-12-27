import AppKit
import CoreText

/// Words with math between dollar signs, for node text, labels, notes and titles.
///
///     let label = MathText.block("If $T$ is onto", MathTypeface(size: 25), width: 200, isBalanced: true)
///     label.draw(in: cg, at: corner, ink)          // y pointing down, as on screen
///
/// Core Text breaks the lines and treats each formula as one character, so words wrap as they do without math.
public enum MathText {
    enum Run: Equatable {
        case words(String)
        case math(String)
    }

    public static func hasMath(_ text: String) -> Bool { runs(in: text).contains { if case .math = $0 { true } else { false } } }

    /// The text as it is said or shown without math: "$T^2$ is zero" gives "T² is zero".
    public static func spoken(_ text: String) -> String {
        runs(in: text).map { run in
            switch run {
            case let .words(words): return words
            case let .math(latex): return PlainMath.text(latex)
            }
        }.joined()
    }

    /// Broken into lines no wider than `width`. A word or formula that is too wide makes the type smaller.
    /// `isBalanced` finds the narrowest block with as many lines, which avoids a lone last word. A block that was measured
    /// that way breaks at the same places when it is made again at its own width.
    public static func block(_ text: String, _ face: MathTypeface, width: CGFloat, isBalanced: Bool = false) -> MathTextBlock {
        let key = MathTextCache.Key(text: text, face: face, width: (max(width, 1) * 2).rounded(.up) / 2, isBalanced: isBalanced)
        if let known = MathTextCache.shared[key] { return known }
        let setter = MathTextSetter(runs(in: text), face, width: key.width)
        let block = MathTextBlock(setter.lines(isBalanced: isBalanced))
        if !setter.isProvisional { MathTextCache.shared[key] = block }
        return block
    }

    /// As in Markdown, a dollar sign opens math before a character and closes it after one, unless a digit follows.
    /// So "$5 and $10" stays money. Math that is not closed counts when it has a command, since labels may be cut.
    static func runs(in text: String) -> [Run] {
        guard text.contains("$") || text.contains(#"\("#) else { return text.isEmpty ? [] : [.words(text)] }
        let source = Array(text.replacing(#"\("#, with: "$").replacing(#"\)"#, with: "$").replacing(#/\$\$(\S(?:[^$]*\S)?)\$\$/#) { "$\($0.output.1)$" })
        var (runs, words, index): ([Run], String, Int) = ([], "", 0)
        while index < source.count {
            if source[index] == "\\", index + 1 < source.count, source[index + 1] == "$" {
                words.append("$")
                index += 2
                continue
            }
            guard source[index] == "$", let end = mathEnd(source, from: index + 1) else {
                words.append(source[index])
                index += 1
                continue
            }
            if !words.isEmpty { runs.append(.words(words)) }
            words = ""
            runs.append(.math(String(source[(index + 1)..<end])))
            index = end + 1
        }
        return words.isEmpty ? runs : runs + [.words(words)]
    }

    private static func mathEnd(_ source: [Character], from start: Int) -> Int? {
        guard start < source.count, !source[start].isWhitespace, source[start] != "$" else { return nil }
        var isEscaped = false
        for index in start..<source.count {
            if source[index] == "$", !isEscaped {
                let isFollowedByDigit = index + 1 < source.count && ("0"..."9").contains(source[index + 1])
                return source[index - 1].isWhitespace || isFollowedByDigit ? nil : index
            }
            isEscaped = source[index] == "\\" && !isEscaped
        }
        return source[start...].contains("\\") ? source.count : nil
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
    private let lines: [Line]

    init(_ lines: [Line]) {
        self.lines = lines
        size = CGSize(width: lines.map(\.width).max() ?? 0, height: lines.reduce(0) { $0 + $1.above + $1.below })
        baseline = lines.first?.above ?? 0
    }

    /// Typesets the math in a color now, so that drawing in it later takes no time.
    public func prepare(_ color: MathTint) {
        for line in lines { for math in line.math { math.layout.prepare(color) } }
    }

    /// Draws from its top left corner in a context whose y axis points down, as on screen.
    public func draw(in cg: CGContext, at corner: CGPoint, _ color: MathTint, isCentered: Bool = false) {
        var top = corner.y
        for line in lines {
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
                math.layout.draw(in: cg, color, weight: math.weight)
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
        let text: String
        let face: MathTypeface
        let width: CGFloat
        let isBalanced: Bool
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
