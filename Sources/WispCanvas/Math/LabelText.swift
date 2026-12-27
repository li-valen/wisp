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
    /// The engine's own rule for a lead such as "1843: ".
    private static let longestLead = 14

    private let content: Content
    let size: CGSize

    init(_ words: EngineText) {
        content = .words(words)
        size = words.size
    }

    /// A single formula, already typeset.
    init(_ layout: MathLayout, em: CGFloat) {
        content = .formula(layout, em: em)
        size = MathDrawing(layout, size: em, color: .black, weight: MathRenderer.displayWeight).size
    }

    /// `height` is the room there is when a label is drawn. While it is measured there is no limit, and a wide formula may
    /// make it wider than `width`.
    init(_ text: String, type: InkType, width: CGFloat, height: CGFloat = .infinity, isCentered: Bool? = nil) {
        guard MathText.hasMath(text) else {
            let words = EngineText(text, type: type, width: width, height: height, isCentered: isCentered)
            (content, size) = (.words(words), words.size)
            return
        }
        let isCentered = isCentered ?? type.isCentered
        let room = CGSize(width: height.isFinite ? width : .infinity, height: height)
        let (block, scale) = Self.fitted(text, type, width: width, in: room, isCentered: isCentered)
        content = .mixed(block, scale: scale, isCentered: isCentered)
        size = CGSize(width: (block.size.width * scale).rounded(.up), height: block.size.height * scale)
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
            MathText.block(paragraphs(of: text, type), width: width / scale, isBalanced: isCentered, mayStretch: !room.height.isFinite)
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

    /// As in the engine, a short lead with a digit in it stands on its own line in bold.
    static func paragraphs(of text: String, _ type: InkType) -> [MathText.Paragraph] {
        guard case .node = type, let colon = text.range(of: ": ") else { return [.init(text, face(type))] }
        let (lead, rest) = (String(text[..<colon.lowerBound]), String(text[colon.upperBound...]))
        guard lead.count <= longestLead, lead.contains(where: \.isNumber), !lead.contains("$"), !rest.isEmpty else {
            return [.init(text, face(type))]
        }
        return [.init(lead, MathTypeface(font: type.leadFont)), .init(rest, face(type))]
    }

    /// The engine's font, in rows as tall as the engine makes them.
    static func face(_ type: InkType) -> MathTypeface {
        MathTypeface(font: type.font, rowHeight: InkTextSizes.shared.size(of: "x", in: type, width: .greatestFiniteMagnitude).height)
    }
}
