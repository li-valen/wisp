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
        public let over: MathBoard.Map.ID
        /// The same place as a part of the length of the arrow above.
        public let overAt: CGFloat
    }

    /// The sign for an isomorphism, which lies along its arrow.
    public struct Tilde: Equatable, Sendable {
        public let center: CGPoint
        /// The direction of the arrow beside it, with length 1.
        public let direction: CGPoint

        /// Around it at scale 1.
        var frame: CGRect {
            let (long, short) = (DiagramMetrics.tildeLength, 2 * DiagramMetrics.tildeHalfHeight)
            let (x, y) = (abs(direction.x), abs(direction.y))
            return CGRect(middle: center, size: CGSize(width: x * long + y * short, height: y * long + x * short))
        }
    }

    public struct Arrow: Equatable, Sendable, Identifiable {
        public let id: MathBoard.Map.ID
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

    public let title: String
    /// The sheet of paper.
    public let size: CGSize
    /// The room that the layout was given.
    let room: CGSize
    /// The size of labels, lines and heads, where 1 is their natural size.
    public let scale: CGFloat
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
    func moved(zoom: CGFloat, by offset: CGPoint, onto sheet: CGSize? = nil) -> LaidOutDiagram {
        func place(_ point: CGPoint) -> CGPoint { point * zoom + offset }
        func place(_ frame: CGRect) -> CGRect {
            CGRect(origin: place(frame.origin), size: CGSize(width: frame.width * zoom, height: frame.height * zoom))
        }
        return LaidOutDiagram(
            title: title, size: sheet ?? size, room: room, scale: scale * zoom,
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

    /// The diagram while it streams in, on a sheet that hugs it. It grows to the right and down, and objects stay put.
    public func growing() -> LaidOutDiagram {
        let corner = Page(size: room, title: title).area.origin
        return onSheet(around: contentBounds.union(CGRect(origin: corner, size: .zero)), of: self, isCentered: false)
    }

    /// The diagram as it should rest once it has stopped growing: as large as its room allows, on a sheet that is then cut
    /// down to it.
    public func settled() -> LaidOutDiagram {
        let area = Page(size: room, title: title).area
        let content = contentBounds
        guard !area.isEmpty, !content.isNull, content.width > 0, content.height > 0 else { return self }
        let fit = min(area.width / content.width, (area.height - DiagramMetrics.headroom) / content.height)
        let zoom = min(fit, max(1, DiagramMetrics.largestScale / max(scale, 0.01)))
        let zoomed = moved(zoom: zoom, by: .zero)
        let bounds = zoomed.contentBounds
        return onSheet(around: bounds.union(bounds.offsetBy(dx: 0, dy: -DiagramMetrics.headroom)), of: zoomed, isCentered: true)
    }

    private func onSheet(around content: CGRect, of diagram: LaidOutDiagram, isCentered: Bool) -> LaidOutDiagram {
        guard let sheet = MathSheet(content: content, title: title, room: room) else { return self }
        return diagram.moved(zoom: 1, by: isCentered ? sheet.centered : sheet.leading, onto: sheet.size)
    }
}
