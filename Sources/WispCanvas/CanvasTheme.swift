import CoreGraphics
import SwiftUI

/// Warm ink: one confident pen on cream paper, and a few markers for color.
///
/// Every view uses `light`, also on a Mac in dark mode. No view uses `dark`.
///
/// Every text color here has at least 4.5:1 contrast on every surface it is drawn on. The tests check that.
public struct CanvasTheme: Equatable, Sendable {
    /// How one kind of node is inked.
    public struct NodeInk: Equatable, Sendable {
        public let fill: InkColor
        public let outline: InkColor
        public let text: InkColor
        public let weight: CGFloat
    }

    /// A marker color, and the ink of the same hue that is dark or light enough for text on paper.
    public struct Marker: Equatable, Sendable {
        public let tint: InkColor
        public let ink: InkColor
        /// For a hue that turns gray when its tint is laid thinly over the paper: a deeper one, laid on thicker.
        let deepWash: InkColor?

        public init(tint: InkColor, ink: InkColor, deepWash: InkColor? = nil) { (self.tint, self.ink, self.deepWash) = (tint, ink, deepWash) }
    }

    public let paper: InkColor
    /// The far corner of the paper, for a slight fall of light.
    public let paperShade: InkColor
    public let paperEdge: InkColor
    /// Cards that lie on the paper, such as the columns of a comparison.
    public let card: InkColor
    public let ink: InkColor
    public let softInk: InkColor
    public let hairline: InkColor
    /// Wisp's coral, for whatever deserves the first look.
    public let accent: InkColor
    /// Text on the accent and on every marker tint.
    public let onTint: InkColor
    public let coral: Marker
    public let sage: Marker
    public let lilac: Marker
    public let apricot: Marker
    /// Strength of the marker behind a group.
    public let washStrength: Double
    /// True when the highlighter covers the whole title of a column, with dark words on it. On dark paper a half-height
    /// stroke behind light words would have to be dimmed until the columns look alike.
    public let isHighlightBroad: Bool
    /// Strength of the marker on bars that are not the one to look at.
    public let quietBarStrength: Double
    private let nodes: [NodeKind: NodeInk]

    public func node(_ kind: NodeKind) -> NodeInk { nodes[kind] ?? NodeInk(fill: card, outline: ink, text: ink, weight: 1.7) }

    /// Colors for columns and groups, in the order they arrive.
    public func marker(_ index: Int) -> Marker { [sage, apricot, lilac, coral][index % 4] }
    /// The marker behind a group, as it lies on the paper.
    public func groupWash(_ index: Int) -> InkColor { marker(index).deepWash ?? marker(index).tint.opacity(washStrength) }
    public func columnMarker(_ index: Int) -> Marker { [coral, sage, lilac, apricot][index % 4] }
}

// MARK: - The two papers

public extension CanvasTheme {
    static let brandCoral = InkColor(0xFF6B4A)
    /// The same coral for thin lines and small labels over other apps, deep enough for white words.
    static let markCoral = InkColor(0xF2542D)
    static let brandCream = InkColor(0xFFF4E8)
    static let brandPlum = InkColor(0x2A1A2E)
    static let brandSage = InkColor(0x8FBF9F)

    static let light = CanvasTheme(
        paper: brandCream, paperShade: InkColor(0xFDEBDA), paperEdge: InkColor(0x2A1A2E, alpha: 0.14), card: InkColor(0xFFFCF7),
        ink: brandPlum, softInk: InkColor(0x6A5168), hairline: InkColor(0x2A1A2E, alpha: 0.36).over(brandCream),
        accent: brandCoral, onTint: brandPlum,
        coral: Marker(tint: brandCoral, ink: InkColor(0xA4310F)), sage: Marker(tint: brandSage, ink: InkColor(0x2C6246)),
        lilac: Marker(tint: InkColor(0xCDB7EA), ink: InkColor(0x6A47A0)), apricot: Marker(tint: InkColor(0xFFC58A), ink: InkColor(0x8F4E0C)),
        washStrength: 0.26, isHighlightBroad: false, quietBarStrength: 0.62,
        nodes: [
            .start: NodeInk(fill: brandCoral, outline: brandPlum, text: brandPlum, weight: 1.9),
            .step: NodeInk(fill: InkColor(0xFFFCF7), outline: brandPlum, text: brandPlum, weight: 1.7),
            .decision: NodeInk(fill: InkColor(0xFFC98F), outline: brandPlum, text: brandPlum, weight: 1.8),
            .data: NodeInk(fill: InkColor(0xDCCBF1), outline: brandPlum, text: brandPlum, weight: 1.7),
            .result: NodeInk(fill: brandSage, outline: brandPlum, text: brandPlum, weight: 1.9),
            .note: NodeInk(fill: InkColor(0xFFE7B8), outline: InkColor(0x6A5168), text: brandPlum, weight: 1.1),
        ]
    )

    static let dark = CanvasTheme(
        paper: brandPlum, paperShade: InkColor(0x221425), paperEdge: InkColor(0xFFF4E8, alpha: 0.16), card: InkColor(0x37243C),
        ink: brandCream, softInk: InkColor(0xCDB6C4), hairline: InkColor(0xFFF4E8, alpha: 0.34).over(brandPlum),
        accent: brandCoral, onTint: brandPlum,
        coral: Marker(tint: brandCoral, ink: InkColor(0xFFA68F)),
        sage: Marker(tint: brandSage, ink: InkColor(0xA6D3B5), deepWash: InkColor(0x2F5644, alpha: 0.6)),
        lilac: Marker(tint: InkColor(0xBDA3E2), ink: InkColor(0xD5C2F2)), apricot: Marker(tint: InkColor(0xFFBE7D), ink: InkColor(0xFFCB95)),
        washStrength: 0.17, isHighlightBroad: true, quietBarStrength: 0.5,
        nodes: [
            .start: NodeInk(fill: brandCoral, outline: brandCream, text: brandPlum, weight: 1.9),
            .step: NodeInk(fill: InkColor(0x3E2A44), outline: brandCream, text: brandCream, weight: 1.7),
            .decision: NodeInk(fill: InkColor(0xFFBE7D), outline: brandCream, text: brandPlum, weight: 1.8),
            .data: NodeInk(fill: InkColor(0x4B3870), outline: InkColor(0xCDB7EA), text: brandCream, weight: 1.7),
            .result: NodeInk(fill: InkColor(0x2F5644), outline: InkColor(0xA6D3B5), text: brandCream, weight: 1.9),
            .note: NodeInk(fill: InkColor(0x45303A), outline: InkColor(0xCDB6C4), text: brandCream, weight: 1.1),
        ]
    )
}

// MARK: - Type and measures

public extension CanvasTheme {
    /// The size of a text in the type it is drawn in. Hand this to `BoardLayout.layout`. Safe on any thread.
    static func measure(_ text: String, _ kind: NodeKind, _ width: CGFloat) -> CGSize {
        InkTextSizes.shared.size(of: text, in: .node(kind), width: width)
    }

    /// The type steps, largest first. The smallest is a line label, and `BoardLayout.readableScale` keeps it at 13 points.
    static let titleType: CGFloat = 26
    static let headingType: CGFloat = 17.5
    static let nodeType: CGFloat = 15
    static let smallestType: CGFloat = 14.5

    static let cornerRadius: CGFloat = 22
    /// How long an element takes to appear, with the wait it gets when several arrive together.
    static let arrival: TimeInterval = 0.21
    static let longestWait: TimeInterval = 0.06
}

public extension BoardLayout {
    /// A layout in the theme's own type.
    static func layout(_ board: Board, in size: CGSize) -> LaidOutBoard {
        layout(board, in: size, measure: CanvasTheme.measure)
    }

    /// A layout in the theme's own type, on a sheet that gets wider before anything gets too small to read.
    static func layout(_ board: Board, preferring size: CGSize, upTo room: CGSize) -> LaidOutBoard {
        layout(board, preferring: size, upTo: room, measure: CanvasTheme.measure)
    }
}

public extension LaidOutBoard {
    /// The finished board on a sheet of its own size, with room for its title in the theme's type.
    func settled() -> LaidOutBoard { settled(titleWidth: titleWidth) }

    /// The board on a sheet that grows with it. Use this for every line of the stream.
    func growing() -> LaidOutBoard { growing(titleWidth: titleWidth) }

    /// The whole board, with everything where it was while it grew.
    func finished() -> LaidOutBoard { finished(titleWidth: titleWidth) }

    private var titleWidth: CGFloat {
        InkTextSizes.shared.size(of: title?.text ?? "", in: .title, width: .greatestFiniteMagnitude).width
    }
}
