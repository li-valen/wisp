import AppKit
import CoreText
import os

/// The type styles of a drawing. Headings and margin notes are in a serif, and what sits in a shape is in a sans.
enum InkType: Hashable, Sendable {
    case title, heading
    case node(NodeKind)
    /// The value of a bar, and the value and the name of the one that counts most.
    case figure, loudFigure, loudName
    case mark
    /// The label of a mark on a screen.
    case pill
    case number

    var font: CTFont { InkFonts.font(for: self) }

    /// Extra room after each character. Digits get some, or the point in "9.9" is lost between them.
    var tracking: CGFloat { self == .figure || self == .loudFigure ? 0.3 : 0 }

    /// For the date in "1969: people walk on the Moon", which gets a line of its own.
    var leadFont: CTFont { InkFonts.lead }

    var isCentered: Bool {
        if case .node = self { return true }
        return self == .number
    }
}

private enum InkFonts {
    static let title = serif(CanvasTheme.titleType, .bold)
    static let heading = serif(CanvasTheme.headingType, .bold)
    static let lead = serif(CanvasTheme.headingType, .bold)
    static let mark = NSFont.systemFont(ofSize: 14, weight: .semibold) as CTFont
    static let pill = NSFont.systemFont(ofSize: 14, weight: .bold) as CTFont
    static let number = serif(15, .heavy)
    static let figure = evenDigits(serif(CanvasTheme.smallestType, .medium))
    static let loudFigure = evenDigits(serif(CanvasTheme.headingType, .bold))
    static let loudName = serif(CanvasTheme.smallestType, .bold)
    static let nodes: [NodeKind: CTFont] = [
        .start: sans(.semibold), .result: sans(.semibold), .step: sans(.medium), .decision: sans(.semibold), .data: sans(.medium),
        .note: serif(CanvasTheme.smallestType, .medium),
    ]

    static func font(for type: InkType) -> CTFont {
        switch type {
        case .title: return title
        case .heading: return heading
        case let .node(kind): return nodes[kind] ?? mark
        case .mark: return mark
        case .pill: return pill
        case .number: return number
        case .figure: return figure
        case .loudFigure: return loudFigure
        case .loudName: return loudName
        }
    }

    private static func sans(_ weight: NSFont.Weight) -> CTFont { NSFont.systemFont(ofSize: CanvasTheme.nodeType, weight: weight) }

    private static func serif(_ size: CGFloat, _ weight: NSFont.Weight) -> CTFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    /// The same font with digits of one width, so that numbers can be compared by their shape.
    private static func evenDigits(_ font: CTFont) -> CTFont {
        let feature = [kCTFontFeatureTypeIdentifierKey: kNumberSpacingType, kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector]
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary)
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }
}

/// Text broken into lines once. The same code measures for the layout and draws, so the two always agree.
/// CoreText lines never change after they are made, which is what makes this safe to share.
struct InkText: @unchecked Sendable {
    private struct Line {
        let line: CTLine
        let width: CGFloat
        let top: CGFloat
        let height: CGFloat
        let ascent: CGFloat
    }

    private static let leading: CGFloat = 1.17
    private let lines: [Line]
    private let isCentered: Bool
    let size: CGSize

    /// `height` cuts the text to the lines that fit, with an ellipsis at the end.
    init(_ text: String, type: InkType, width: CGFloat, height: CGFloat = .infinity, isCentered: Bool? = nil) {
        let isCentered = isCentered ?? type.isCentered
        let paragraphs = Self.paragraphs(of: text, type: type)
        let all = paragraphs.flatMap { Self.lines(of: $0.text, font: $0.font, tracking: type.tracking, width: width, isBalanced: isCentered) }
        let kept = Self.cut(all, to: height, width: width)
        self.isCentered = isCentered
        lines = kept.reduce(into: []) { placed, item in
            let ascent = CTFontGetAscent(item.font)
            let top = placed.last.map { $0.top + $0.height } ?? 0
            placed.append(Line(
                line: item.line, width: CGFloat(CTLineGetTypographicBounds(item.line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(item.line)),
                top: top, height: Self.rowHeight(item.font), ascent: ascent
            ))
        }
        size = CGSize(width: (lines.map(\.width).max() ?? 0).rounded(.up), height: lines.last.map { $0.top + $0.height } ?? 0)
    }

    /// Draws in a context whose y axis points down.
    func draw(in context: CGContext, at origin: CGPoint, scale: CGFloat, color: CGColor) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(color)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for item in lines {
            let slack = (item.height - item.height / Self.leading) / 2
            context.textPosition = CGPoint(x: isCentered ? (size.width - item.width) / 2 : 0, y: item.top + slack + item.ascent)
            CTLineDraw(item.line, context)
        }
        context.restoreGState()
    }
}

// MARK: - Breaking lines

private extension InkText {
    struct Piece {
        let line: CTLine
        let font: CTFont
        /// The paragraph it is from, and where in it the line starts.
        let text: String
        let start: Int
    }

    static let longestLead = 14

    /// A short lead with a digit in it, as in "1957: Sputnik", stands on its own line in bold.
    static func paragraphs(of text: String, type: InkType) -> [(text: String, font: CTFont)] {
        guard case .node = type, let colon = text.range(of: ": "), !text.contains("\n") else {
            return text.components(separatedBy: "\n").map { ($0, type.font) }
        }
        let (lead, rest) = (String(text[..<colon.lowerBound]), String(text[colon.upperBound...]))
        guard lead.count <= longestLead, lead.contains(where: \.isNumber), !rest.isEmpty else { return [(text, type.font)] }
        return [(lead, type.leadFont), (rest, type.font)]
    }

    static func attributed(_ text: String, _ font: CTFont, tracking: CGFloat = 0) -> CFAttributedString {
        NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTTrackingAttributeName as String): tracking,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
    }

    static func rowHeight(_ font: CTFont) -> CGFloat { ((CTFontGetAscent(font) + CTFontGetDescent(font)) * leading).rounded(.up) }

    static func lines(of text: String, font: CTFont, tracking: CGFloat, width: CGFloat, isBalanced: Bool) -> [Piece] {
        let typesetter = CTTypesetterCreateWithAttributedString(attributed(text, font, tracking: tracking))
        let length = (text as NSString).length
        let limit = max(Double(width), 1) + 0.01
        let ranges = breaks(typesetter, length: length, width: limit)
        let best = isBalanced && ranges.count > 1 ? balanced(typesetter, length: length, width: limit, count: ranges.count) : ranges
        return best.map { Piece(line: CTTypesetterCreateLine(typesetter, $0), font: font, text: text, start: $0.location) }
    }

    static func breaks(_ typesetter: CTTypesetter, length: Int, width: Double) -> [CFRange] {
        var ranges: [CFRange] = []
        var start = 0
        while start < length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, width))
            ranges.append(CFRange(location: start, length: min(count, length - start)))
            start += count
        }
        return ranges
    }

    /// The narrowest lines that need no more rows, so that no word is left alone on the last one.
    static func balanced(_ typesetter: CTTypesetter, length: Int, width: Double, count: Int) -> [CFRange] {
        var (low, high) = (width * 0.5, width)
        for _ in 0 ..< 6 {
            let middle = (low + high) / 2
            if breaks(typesetter, length: length, width: middle).count <= count { high = middle } else { low = middle }
        }
        let narrow = breaks(typesetter, length: length, width: high)
        return splitsWord(narrow, typesetter) ? breaks(typesetter, length: length, width: width) : narrow
    }

    /// True when a line ends inside a word because the word alone is too wide.
    static func splitsWord(_ ranges: [CFRange], _ typesetter: CTTypesetter) -> Bool {
        ranges.dropLast().contains { range in
            CTLineGetTrailingWhitespaceWidth(CTTypesetterCreateLine(typesetter, range)) == 0
        }
    }

    /// Keeps the lines that fit. The last one then runs on from where it starts, up to an ellipsis at the edge.
    static func cut(_ lines: [Piece], to height: CGFloat, width: CGFloat) -> [Piece] {
        guard height.isFinite, !lines.isEmpty else { return lines }
        let ends = lines.reduce(into: [CGFloat]()) { $0.append(($0.last ?? 0) + rowHeight($1.font)) }
        let room = max(1, ends.prefix { $0 <= height + 1 }.count)
        guard lines.count > room else { return lines }
        let last = lines[room - 1]
        let rest = (last.text as NSString).substring(from: last.start)
        let line = CTLineCreateWithAttributedString(attributed(rest, last.font))
        let dots = CTLineCreateWithAttributedString(attributed("\u{2026}", last.font))
        // CoreText can end a little past the width it is given.
        let short = [4, 10, 20].lazy.map { CTLineCreateTruncatedLine(line, max(Double(width) - $0, 1), .end, dots) ?? last.line }
            .first { CTLineGetTypographicBounds($0, nil, nil, nil) <= Double(width) - 1 } ?? last.line
        return lines.prefix(room - 1) + [Piece(line: short, font: last.font, text: last.text, start: last.start)]
    }
}

/// Sizes that were measured before. A board is laid out again for every line of the stream, mostly with the same texts.
final class InkTextSizes: Sendable {
    private struct Key: Hashable {
        let text: String
        let type: InkType
        let width: CGFloat
    }

    static let shared = InkTextSizes()
    private static let limit = 1000
    private let sizes = OSAllocatedUnfairLock(initialState: [Key: CGSize]())

    func size(of text: String, in type: InkType, width: CGFloat) -> CGSize {
        let key = Key(text: text, type: type, width: width)
        if let known = sizes.withLock({ $0[key] }) { return known }
        let size = InkText(text, type: type, width: width).size
        sizes.withLock { sizes in
            if sizes.count >= Self.limit { sizes.removeAll(keepingCapacity: true) }
            sizes[key] = size
        }
        return size
    }
}
