import CoreGraphics

/// A diagram as geometry, ready to draw. In points, with the origin at the top left.
public struct LaidOutDiagram: Equatable, Sendable {
    public struct Label: Equatable, Sendable {
        public let latex: String
        public let frame: CGRect
    }

    public struct Object: Equatable, Sendable, Identifiable {
        public let id: String
        public let latex: String
        /// The box around the label, at whose edges the arrows stop.
        public let frame: CGRect
    }

    /// A gap in an arrow where another one passes over it.
    public struct Cut: Equatable, Sendable {
        /// Where the gap is, as a part of the arrow's length.
        public let at: CGFloat
        /// Half the length of the gap, in points.
        public let reach: CGFloat
        public let over: Diagram.Map.ID
        /// The same place as a part of the length of the arrow above.
        public let overAt: CGFloat
    }

    /// The sign for an isomorphism, which lies along its arrow.
    public struct Tilde: Equatable, Sendable {
        public let center: CGPoint
        /// The direction of the arrow beside it, with length 1.
        public let direction: CGPoint
    }

    public struct Arrow: Equatable, Sendable, Identifiable {
        public let id: Diagram.Map.ID
        public let kind: MapKind
        /// From the edge of one label to the edge of the other.
        public let route: DiagramRoute
        public let label: Label?
        public let tilde: Tilde?
        public let cuts: [Cut]
    }

    public struct Face: Equatable, Sendable, Identifiable {
        public struct Badge: Equatable, Sendable {
            public let center: CGPoint
            public let radius: CGFloat
        }

        public let id: Set<String>
        public let ids: [String]
        /// Runs through the middle of the objects and along the maps between them.
        public let outline: [CGPoint]
        /// The corners of a flat tile inside the face, clear of lines and labels. Empty when it would be too small. Drawn
        /// with a round line of `DiagramMetrics.tileCorner` around it.
        let tile: [CGPoint]
        /// Where the sign goes, or nil when there is no room that is clear of lines and labels.
        public let badge: Badge?
    }

    public let size: CGSize
    /// The size of labels, lines and heads, where 1 is their natural size.
    public let scale: CGFloat
    public let title: Label?
    public let objects: [Object]
    public let arrows: [Arrow]
    public let faces: [Face]
    public let focusedID: String?

    /// The object the voice is on, if it is on the board.
    public var focusTarget: String? { objects.contains { $0.id == focusedID } ? focusedID : nil }

    /// The box around everything that is drawn, without the title. Null when that is nothing.
    public var contentBounds: CGRect {
        let reach = DiagramMetrics.headHalfWidth * scale
        let frames = objects.map(\.frame) + arrows.compactMap(\.label?.frame)
        let routes = arrows.map { $0.route.points.bounds.insetBy(dx: -reach, dy: -reach) }
        let tildes = arrows.compactMap(\.tilde).map {
            CGRect(middle: $0.center, size: CGSize(width: DiagramMetrics.tildeLength * scale, height: DiagramMetrics.tildeLength * scale))
        }
        return (frames + routes + tildes).reduce(.null) { $0.union($1) }
    }
}

extension LaidOutDiagram {
    /// Everything but the title, scaled by `zoom` around the origin and then moved.
    func moved(zoom: CGFloat, by offset: CGPoint) -> LaidOutDiagram {
        func place(_ point: CGPoint) -> CGPoint { point * zoom + offset }
        func place(_ frame: CGRect) -> CGRect {
            CGRect(origin: place(frame.origin), size: CGSize(width: frame.width * zoom, height: frame.height * zoom))
        }
        return LaidOutDiagram(
            size: size, scale: scale * zoom, title: title,
            objects: objects.map { Object(id: $0.id, latex: $0.latex, frame: place($0.frame)) },
            arrows: arrows.map { arrow in
                Arrow(
                    id: arrow.id, kind: arrow.kind, route: arrow.route.mapped(place),
                    label: arrow.label.map { Label(latex: $0.latex, frame: place($0.frame)) },
                    tilde: arrow.tilde.map { Tilde(center: place($0.center), direction: $0.direction) },
                    cuts: arrow.cuts.map { Cut(at: $0.at, reach: $0.reach * zoom, over: $0.over, overAt: $0.overAt) }
                )
            },
            faces: faces.map { face in
                Face(
                    id: face.id, ids: face.ids, outline: face.outline.map(place), tile: face.tile.map(place),
                    badge: face.badge.map { Face.Badge(center: place($0.center), radius: $0.radius * zoom) }
                )
            },
            focusedID: focusedID
        )
    }

    /// The diagram as it should rest once it has stopped growing: in the middle, and as large as its area allows. While it
    /// streams in, use the layout as it is, which keeps the objects in place.
    public func settled() -> LaidOutDiagram {
        let area = DiagramPage(size: size, title: title?.latex ?? "").area
        let content = contentBounds
        guard !area.isEmpty, !content.isNull, content.width > 0, content.height > 0 else { return self }
        let room = min(area.width / content.width, area.height / content.height)
        let zoom = min(room, max(1, DiagramMetrics.largestScale / max(scale, 0.01)))
        let middle = CGPoint(x: content.midX, y: content.midY)
        return moved(zoom: zoom, by: CGPoint(x: area.midX, y: area.midY) - middle * zoom)
    }
}

/// The parts of the board's area, divided as on every other board: a line for the title, and the rest.
struct DiagramPage {
    static let titleHeight: CGFloat = 48
    let title: LaidOutDiagram.Label?
    let area: CGRect

    init(size: CGSize, title text: String) {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else {
            title = nil
            area = .zero
            return
        }
        let margin = min(24, min(size.width, size.height) * 0.06)
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
        guard !text.isEmpty else {
            title = nil
            area = inner
            return
        }
        let height = min(Self.titleHeight, inner.height * 0.2)
        let bands = inner.divided(atDistance: height, from: .minYEdge)
        title = LaidOutDiagram.Label(latex: text, frame: bands.slice)
        area = bands.remainder.divided(atDistance: height * 0.5, from: .minYEdge).remainder
    }
}
