import CoreGraphics

/// A board with a place for everything on it. All geometry is in points inside `size`, with a top-left origin.
///
/// The layout shrinks a board that is too big for `size`, and has already applied `scale` to everything here. Set text at
/// its normal size and scale the drawing of it: a font that is made smaller instead can break its lines elsewhere.
public struct LaidOutBoard: Equatable, Sendable {
    public struct Label: Equatable, Sendable {
        public let text: String
        public let frame: CGRect
    }

    public struct Node: Equatable, Sendable, Identifiable {
        public let id: String
        public let text: String
        public let kind: NodeKind
        /// Lines end exactly on this shape, so fill and stroke it as it is: `shape.path(in: frame)`.
        public let shape: NodeShape
        public let frame: CGRect
        public let textFrame: CGRect
        /// The group it belongs to. Only flow and tree boards also give groups a frame.
        public let groupID: String?
    }

    public struct Edge: Equatable, Sendable, Identifiable {
        public let id: Board.Edge.ID
        /// Runs from `from` to `to`, so trimming it from 0 to 1 draws it on. The arrowhead goes at its end.
        public let curve: EdgeCurve
        public let label: Label?
        public var from: String { id.from }
        public var to: String { id.to }
    }

    public struct Group: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: Label?
        public let frame: CGRect
    }

    /// The axis of a timeline. A tick is a dot on the axis, joined to its node by a stem.
    public struct Timeline: Equatable, Sendable {
        public struct Tick: Equatable, Sendable, Identifiable {
            /// The id of its node.
            public let id: String
            public let center: CGPoint
            /// Where the stem meets the node.
            public let stemEnd: CGPoint
        }

        public let start: CGPoint
        public let end: CGPoint
        public let tickRadius: CGFloat
        public let ticks: [Tick]
    }

    public struct Column: Equatable, Sendable {
        public struct Item: Equatable, Sendable {
            public let frame: CGRect
            public let label: Label
        }

        public let frame: CGRect
        public let title: Label?
        public let items: [Item]
    }

    public struct Bar: Equatable, Sendable, Identifiable {
        public let label: Label
        public let value: Double
        public let valueLabel: Label
        /// Starts at the zero line, which is its right side when `value` is negative.
        public let frame: CGRect
        public var id: String { label.text }
    }

    /// A chart of dots.
    public struct Plot: Equatable, Sendable {
        public struct Tick: Equatable, Sendable {
            /// Where its grid line starts, on the left side or the bottom of the plot.
            public let position: CGPoint
            public let label: Label
        }

        public struct Dot: Equatable, Sendable {
            public let center: CGPoint
            /// Nil when the dot has no label, or no room for one.
            public let label: Label?
        }

        public let frame: CGRect
        public let xTicks: [Tick]
        public let yTicks: [Tick]
        public let dotRadius: CGFloat
        public let dots: [Dot]
    }

    /// How the board was laid out. It differs from the board's own kind only when that kind had nothing to show.
    public let kind: BoardKind
    public let size: CGSize
    public let scale: CGFloat
    public let title: Label?
    public let nodes: [Node]
    public let edges: [Edge]
    public let groups: [Group]
    public let timeline: Timeline?
    public let columns: [Column]
    public let bars: [Bar]
    public let plot: Plot?
    public let focusedID: String?
    /// Everything but the title. Flows start at the leading side so that nodes stay put while a board streams in.
    public let contentBounds: CGRect

    /// The same board with its content in the middle, for when it has stopped growing.
    public func centered() -> LaidOutBoard {
        let area = Page(size: size, title: title?.text ?? "").area
        let move = Placement(scale: 1, x: area.midX - contentBounds.midX, y: area.midY - contentBounds.midY)
        let drawing = Drawing(
            nodes: nodes, edges: edges, groups: groups, timeline: timeline, columns: columns, bars: bars, plot: plot
        ).placed(by: move)
        return LaidOutBoard(kind: kind, size: size, scale: scale, title: title, drawing: drawing, focusedID: focusedID)
    }

    /// The board when it has stopped growing: as large as its sheet allows, on a sheet that is then cut down to it.
    ///
    /// `titleWidth` is how wide the title is when it is drawn, so that the sheet keeps room for it.
    public func settled(scaledUpTo limit: CGFloat = 1.3, titleWidth: CGFloat = 0) -> LaidOutBoard {
        let page = Page(size: size, title: title?.text ?? "")
        guard contentBounds.width > 0, contentBounds.height > 0 else { return self }
        let room = min(page.area.width / contentBounds.width, page.area.height / contentBounds.height)
        let growth = max(1, min(limit / scale, room))
        let margin = Page.margin(for: size)
        let content = CGSize(width: contentBounds.width * growth, height: contentBounds.height * growth)
        let sheet = CGSize(
            width: min(size.width, (max(content.width, titleWidth) + margin * 2).rounded(.up)),
            height: min(size.height, (page.area.minY + content.height + margin).rounded(.up))
        )
        let move = Placement(
            scale: growth, x: sheet.width / 2 - contentBounds.midX * growth, y: page.area.minY - contentBounds.minY * growth
        )
        let drawing = Drawing(
            nodes: nodes, edges: edges, groups: groups, timeline: timeline, columns: columns, bars: bars, plot: plot
        ).placed(by: move)
        let label = title.map { Label(text: $0.text, frame: CGRect(origin: $0.frame.origin, size: CGSize(
            width: sheet.width - margin * 2, height: $0.frame.height
        ))) }
        return LaidOutBoard(kind: kind, size: sheet, scale: scale * growth, title: label, drawing: drawing, focusedID: focusedID)
    }

    init(kind: BoardKind, size: CGSize, scale: CGFloat, title: Label?, drawing: Drawing, focusedID: String?) {
        self.kind = kind
        self.size = size
        self.scale = scale
        self.title = title
        nodes = drawing.nodes
        edges = drawing.edges
        groups = drawing.groups
        timeline = drawing.timeline
        columns = drawing.columns
        bars = drawing.bars
        plot = drawing.plot
        contentBounds = drawing.bounds
        self.focusedID = focusedID
    }
}
