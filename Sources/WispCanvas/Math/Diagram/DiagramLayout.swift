import CoreGraphics

/// Turns a diagram into geometry. A pure function of its input: any thread, and the result can be cached.
///
/// Rows share a math axis and columns a center. Arrows stop at the edges of labels, and labels touch nothing. While a
/// diagram streams in, what is drawn stays where it is: the grid grows to the right and down, and only a label that needs
/// more room than its column has moves the others.
public enum DiagramLayout {
    private static let attempts = 14
    /// After these, the whole grid gets wider. Room in one place can keep two arrows at the same narrow angle.
    private static let localAttempts = 7
    private static let firstExtra: CGFloat = 8.4
    private static let extraGrowth: CGFloat = 1.3

    public static func layout(_ diagram: MathBoard, in size: CGSize) -> LaidOutDiagram { layout(diagram, in: size, typesetter: MathTypesetter()) }

    static func layout(_ diagram: MathBoard, in size: CGSize, typesetter: any DiagramTypesetter) -> LaidOutDiagram {
        let page = Page(size: size, title: diagram.title)
        guard !page.area.isEmpty, !diagram.objects.isEmpty else {
            return LaidOutDiagram(
                title: diagram.title, size: size, room: size, scale: 1, objects: [], arrows: [], faces: [], focusedID: diagram.focusedID
            )
        }
        let usual = zoomed(DiagramDraft.Input(diagram, typesetter), in: page.area, size: size)
        guard usual.board.scale < DiagramMetrics.readableScale else { return usual.board }
        let tight = zoomed(DiagramDraft.Input(diagram, typesetter, pitch: DiagramMetrics.tightPitch), in: page.area, size: size)
        return tight.board.scale > usual.board.scale && tight.crowded <= usual.crowded ? tight.board : usual.board
    }

    /// The best layout, made to fit, and the number of its arrows that have no clear place.
    private static func zoomed(_ input: DiagramDraft.Input, in area: CGRect, size: CGSize) -> (board: LaidOutDiagram, crowded: Int) {
        let draft = best(of: input)
        let content = draft.laidOut(size: size)
        let kept = CGRect(origin: .zero, size: .zero).insetBy(dx: -DiagramMetrics.leadingRoom, dy: -DiagramMetrics.topRoom)
        let bounds = content.contentBounds.union(kept)
        let zoom = min(1, area.width / bounds.width, area.height / bounds.height)
        return (content.moved(zoom: zoom, by: area.origin - bounds.origin * zoom), draft.crowded.count)
    }

    /// Lays out until everything is clear, with more room each time between the objects of the arrows that were not.
    private static func best(of input: DiagramDraft.Input) -> DiagramDraft {
        let none = DiagramSpacing.Extra(
            rows: Array(repeating: 0, count: max(0, input.grid.rows - 1)), cols: Array(repeating: 0, count: max(0, input.grid.cols - 1))
        )
        var (extra, amount) = (none, firstExtra)
        var best = DiagramDraft(input, extra: extra)
        var last = best
        for attempt in 1 ..< attempts where !best.crowded.isEmpty {
            extra = widened(extra, for: attempt > localAttempts ? nil : last.crowded, in: input.grid, by: amount)
            amount *= extraGrowth
            last = DiagramDraft(input, extra: extra)
            if last.crowded.count < best.crowded.count { best = last }
        }
        guard !best.crowded.isEmpty else { return best }
        let strayed = DiagramDraft(input, extra: best.extra, mayStray: true)
        return strayed.crowded.count < best.crowded.count ? strayed : best
    }

    /// More room where the crowded links are, or everywhere.
    private static func widened(
        _ extra: DiagramSpacing.Extra, for crowded: [DiagramLink]?, in grid: DiagramCells, by amount: CGFloat
    ) -> DiagramSpacing.Extra {
        guard let crowded else { return DiagramSpacing.Extra(rows: extra.rows.map { $0 + amount }, cols: extra.cols.map { $0 + amount }) }
        /// The gaps between two tracks, or those around a single one.
        func gaps(_ a: Int, _ b: Int) -> Set<Int> { a == b ? [a - 1, a] : Set(min(a, b) ..< max(a, b)) }
        let ends = crowded.map { (grid.cells[$0.from], grid.cells[$0.to]) }
        let rows = ends.reduce(into: Set<Int>()) { $0.formUnion(gaps($1.0.row, $1.1.row)) }
        let cols = ends.reduce(into: Set<Int>()) { $0.formUnion(gaps($1.0.col, $1.1.col)) }
        return DiagramSpacing.Extra(
            rows: extra.rows.enumerated().map { $1 + (rows.contains($0) ? amount : 0) },
            cols: extra.cols.enumerated().map { $1 + (cols.contains($0) ? amount : 0) }
        )
    }
}

/// One attempt at a layout, at scale 1 with the middle of the first column and row at zero.
struct DiagramDraft {
    /// What stays the same between attempts.
    struct Input {
        let diagram: MathBoard
        let grid: DiagramCells
        let sizes: [DiagramLabelSize]
        let links: [DiagramLink]
        /// How far apart rows and columns are, where 1 is as usual.
        let pitch: CGFloat

        init(_ diagram: MathBoard, _ typesetter: any DiagramTypesetter, pitch: CGFloat = 1) {
            self.diagram = diagram
            self.pitch = pitch
            grid = DiagramCells(diagram.objects)
            sizes = diagram.objects.map { typesetter.safeSize($0.latex, as: .object) }
            links = DiagramLinker(diagram: diagram, cells: grid.cells, typesetter: typesetter).links()
        }
    }

    private static let besideSign = DiagramMetrics.clearance - DiagramMetrics.comfort

    let extra: DiagramSpacing.Extra
    private let input: Input
    private let boxes: [CGRect]
    private let middles: [CGPoint]
    private let routed: [DiagramRouter.Routed]
    private let labels: [DiagramLabeler.Placed]
    private let obstacles: [DiagramObstacle]

    init(_ input: Input, extra: DiagramSpacing.Extra, mayStray: Bool = false) {
        self.input = input
        self.extra = extra
        middles = DiagramSpacing(grid: input.grid, sizes: input.sizes, links: input.links, extra: extra, pitch: input.pitch).middles()
        boxes = zip(middles, input.sizes).map { middle, size in
            CGRect(x: middle.x - size.width / 2, y: middle.y - size.ascent, width: size.width, height: size.height)
        }
        let swing = input.pitch < 1 ? DiagramMetrics.tightSwing : 1
        routed = DiagramRouter(cells: input.grid.cells, middles: middles, boxes: boxes, links: input.links, swing: swing).routes()
        let labeler = DiagramLabeler(routed: routed, boxes: boxes, mayStray: mayStray)
        labels = labeler.placed()
        obstacles = labeler.obstacles
    }

    /// The links whose arrow or label has no clear place.
    var crowded: [DiagramLink] { zip(routed, labels).filter { !$0.isClear || !$1.isClear }.map(\.0.link) }

    func laidOut(size: CGSize) -> LaidOutDiagram {
        let cuts = DiagramCrossings(routed: routed, cells: input.grid.cells).cuts()
        let faces = DiagramFacer(
            faces: input.diagram.drawableFaces, objects: input.diagram.objects, routed: routed, middles: middles, obstacles: obstacles,
            // A thin wave close to the sign would look like a part of it.
            boxes: boxes + labels.compactMap(\.label) + labels.compactMap(\.sign).map { $0.insetBy(dx: Self.besideSign, dy: Self.besideSign) }
        ).laidOut()
        return LaidOutDiagram(
            title: input.diagram.title, size: size, room: size, scale: 1,
            objects: zip(input.diagram.objects, boxes).map { LaidOutDiagram.Object(id: $0.id, latex: $0.latex, frame: $1) },
            arrows: routed.indices.map { index in
                let map = routed[index].link.map
                return LaidOutDiagram.Arrow(
                    id: map.id, kind: map.kind, route: routed[index].route,
                    label: labels[index].label.map { LaidOutDiagram.Label(latex: map.latex, frame: $0) },
                    sign: labels[index].sign, cuts: cuts[index]
                )
            },
            faces: faces, focusedID: input.diagram.focusedID
        )
    }
}
