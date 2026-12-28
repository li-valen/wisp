import CoreGraphics
import WispMath

/// What `InkText` is to the engine, for text that may hold math between dollar signs. The same code measures for the
/// layout and draws, so the two always agree.
struct LabelText: Sendable {
    private enum Content: Sendable {
        case words(EngineText)
        case mixed(MathTextBlock, scale: CGFloat, isCentered: Bool)
        case formula(MathLayout, em: CGFloat)
    }

    /// Tried in turn when a label has less room than it needs, before words are left out.
    private static let scales: [CGFloat] = [1, 0.9, 0.8, 0.7]

    private let content: Content
    let size: CGSize
    /// How tall one line is.
    let rowHeight: CGFloat
    /// Half way up the small letters of the first line, from the top. What stands next to a label is centered there.
    let middle: CGFloat

    init(_ words: EngineText) {
        self.init(.words(words), size: words.size, rowHeight: words.size.height, middle: words.size.height / 2)
    }

    private init(_ content: Content, size: CGSize, rowHeight: CGFloat, middle: CGFloat) {
        (self.content, self.size, self.rowHeight, self.middle) = (content, size, rowHeight, middle)
    }

    /// A single formula, already typeset.
    init(_ layout: MathLayout, em: CGFloat) {
        let drawing = MathDrawing(layout, size: em, color: .black, weight: MathRenderer.displayWeight)
        self.init(.formula(layout, em: em), size: drawing.size, rowHeight: drawing.size.height, middle: drawing.axis)
    }

    /// Text that is broken into lines already, for a board of text.
    init(_ block: MathTextBlock) {
        self.init(.mixed(block, scale: 1, isCentered: false), size: block.size, rowHeight: block.rowHeights.last ?? 0, middle: block.size.height / 2)
    }

    /// LaTeX that cannot be read, as plain text in the letters of the formulas around it, which are `em` points large.
    init(unreadable latex: String, em: CGFloat, width: CGFloat) {
        let block = MathText.plain(latex, em: em, width: width)
        self.init(
            .mixed(block, scale: 1, isCentered: false), size: block.size, rowHeight: block.rowHeights.last ?? 0,
            middle: block.baseline - MathRenderer.axis * em
        )
    }

    /// `height` is the room there is when a label is drawn. While it is measured there is no limit, and a wide formula may
    /// make it wider than `width`.
    init(_ text: String, type: InkType, width: CGFloat, height: CGFloat = .infinity, isCentered: Bool? = nil) {
        let row = LabelVoice.rowHeight(of: type)
        guard MathText.hasMath(text) || LabelVoice.isMarked(text) else {
            let words = EngineText(text, type: type, width: width, height: height, isCentered: isCentered)
            self.init(.words(words), size: words.size, rowHeight: row, middle: LabelVoice.middle(of: type))
            return
        }
        let isCentered = isCentered ?? type.isCentered
        let room = CGSize(width: height.isFinite ? width : .infinity, height: height)
        let (block, scale) = Self.fitted(LabelVoice.unmarked(text), type, width: width, in: room, isCentered: isCentered)
        self.init(
            .mixed(block, scale: scale, isCentered: isCentered),
            size: CGSize(width: (block.size.width * scale).rounded(.up), height: block.size.height * scale),
            rowHeight: row * scale, middle: (block.baseline - LabelVoice.halfLetter(of: type)) * scale
        )
    }

    /// Draws in a context whose y axis points down.
    func draw(in context: CGContext, at origin: CGPoint, scale: CGFloat, color: CGColor) {
        if case let .words(words) = content { return words.draw(in: context, at: origin, scale: scale, color: color) }
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        switch content {
        case .words: break
        case let .mixed(block, scale, isCentered):
            context.scaleBy(x: scale, y: scale)
            block.draw(in: context, at: .zero, MathTint(color), isCentered: isCentered)
        case let .formula(layout, em):
            MathDrawing(layout, size: em, color: MathTint(color), weight: MathRenderer.displayWeight).draw(in: context, at: .zero)
        }
        context.restoreGState()
    }
}

// MARK: - Fitting

private extension LabelText {
    static func fitted(
        _ text: String, _ type: InkType, width: CGFloat, in room: CGSize, isCentered: Bool
    ) -> (block: MathTextBlock, scale: CGFloat) {
        func block(_ text: String, _ scale: CGFloat) -> MathTextBlock {
            MathText.block(LabelVoice.paragraphs(of: text, type), width: width / scale, isBalanced: isCentered, mayStretch: !room.height.isFinite)
        }
        func fits(_ block: MathTextBlock, _ scale: CGFloat) -> Bool {
            block.size.width * scale <= room.width + 1 && block.size.height * scale <= room.height + 1
        }
        for scale in scales {
            let whole = block(text, scale)
            if fits(whole, scale) { return (whole, scale) }
        }
        let smallest = scales[scales.count - 1]
        let cuts = cuts(in: text)
        // The most words that fit. A label never ends inside a formula, since half of one could say something else.
        var (low, high) = (0, cuts.count)
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(block(cuts[middle - 1] + "\u{2026}", smallest), smallest) { low = middle } else { high = middle - 1 }
        }
        return (block(low > 0 ? cuts[low - 1] + "\u{2026}" : "\u{2026}", smallest), smallest)
    }

    /// The text up to each space that is not in a formula, shortest first.
    static func cuts(in text: String) -> [String] {
        let formulas = InlineMath.ranges(in: text)
        return text.indices.filter { index in text[index] == " " && !formulas.contains { $0.contains(index) } }.map { String(text[..<$0]) }
    }
}
