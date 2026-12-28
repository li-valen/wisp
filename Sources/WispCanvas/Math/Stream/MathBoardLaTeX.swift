import Foundation
import WispMath

/// A board of math as LaTeX to paste into a problem set. Lines need amsmath and amssymb, a diagram also needs tikz-cd.
public struct MathBoardLaTeX: Equatable, Sendable {
    /// What on the board cannot be read as LaTeX. Lines, rows and columns count from 1, and empty rows and columns do not count.
    public enum Flaw: Equatable, Sendable {
        case line(Int)
        case object(row: Int, col: Int)
        /// The label of the arrow from one place to another.
        case map(row: Int, col: Int, toRow: Int, toCol: Int)
    }

    /// Nil when nothing should be copied, because what is left would say something else than the board.
    public let source: String?
    /// Never silent: whoever copies `source` has to name these.
    public let flaws: [Flaw]
    /// What `source` cannot show of the lines and labels in it.
    public let losses: [PaperLoss]

    /// `source` as a display of its own, so that it can stand next to others. A lone formula has no signs around it otherwise.
    public var display: String? { source.map { $0.contains(#"\begin{align*}"#) || $0.contains(#"\begin{tikzcd}"#) ? $0 : #"\[ \#($0) \]"# } }

    public init(source: String?, flaws: [Flaw], losses: [PaperLoss] = []) {
        (self.source, self.flaws, self.losses) = (source, flaws, losses)
    }
}

extension LiveBoard {
    /// Which kind of math the board shows. Nil for a board that shows none that LaTeX has a form for, such as a plane or a text, and `latex` is
    /// nil for the same boards.
    public var latexKind: MathBoardKind? {
        switch content {
        case .ink, .plane, .text: return nil
        case .lines: return .math
        case .diagram: return .diagram
        }
    }

    public var latex: MathBoardLaTeX? { latex(hasReasons: true) }

    /// Without the reasons, only the formulas of the lines are written.
    public func latex(hasReasons: Bool) -> MathBoardLaTeX? {
        switch content {
        case .ink, .plane, .text: return nil
        case .lines: return LinesLaTeX(math.lines, hasReasons: hasReasons).written()
        case .diagram: return DiagramLaTeX(math).written()
        }
    }
}

/// Lines of math: one formula on its own, or an `align*` block.
private struct LinesLaTeX {
    private struct Line {
        let number: Int
        let paper: PaperLaTeX
        let reason: String
        let losses: [PaperLoss]

        init?(_ line: MathBoard.Line, hasReason: Bool) {
            let note = hasReason ? line.note : ""
            guard let paper = PaperLaTeX(line.latex), let reason = PaperLaTeX.words(note) else { return nil }
            (number, self.paper, self.reason) = (line.number, paper, reason)
            losses = PaperLaTeX.losses(in: line.latex) + PaperLaTeX.losses(inLabel: note)
        }

        /// A line without a relation starts where the others have theirs.
        var row: String {
            let formula = paper.tail.isEmpty ? "& " + paper.formula : paper.lead.isEmpty ? "&" + paper.tail : paper.lead + " &" + paper.tail
            return "  " + formula + (reason.isEmpty ? "" : #" && \text{\#(reason)}"#)
        }
    }

    private let lines: [MathBoard.Line]
    private let papers: [Line?]

    init(_ lines: [MathBoard.Line], hasReasons: Bool) {
        self.lines = lines
        papers = lines.map { Line($0, hasReason: hasReasons) }
    }

    func written() -> MathBoardLaTeX {
        let wrong = lines.indices.filter { papers[$0] == nil }
        let good = papers.compactMap { $0 }
        let flaws = wrong.map { MathBoardLaTeX.Flaw.line(lines[$0].number) }
        guard !good.isEmpty, !wrong.contains(where: isInDerivation) else { return MathBoardLaTeX(source: nil, flaws: flaws) }
        let block = [#"\begin{align*}"#, good.map(\.row).joined(separator: " \\\\\n"), #"\end{align*}"#].joined(separator: "\n")
        return MathBoardLaTeX(source: good.count == 1 ? good[0].paper.formula : block, flaws: flaws, losses: .each(of: good.flatMap(\.losses)))
    }

    /// Whether a line carries on the one above it, or the one below carries on this one.
    private func isInDerivation(_ index: Int) -> Bool { (index > 0 && continues(index)) || (index + 1 < lines.count && continues(index + 1)) }

    private func continues(_ index: Int) -> Bool { papers[index]?.paper.continues ?? PaperLaTeX.seemsToContinue(lines[index].latex) }
}

private extension [PaperLoss] {
    static func each(of all: [PaperLoss]) -> [PaperLoss] { PaperLoss.allCases.filter { all.contains($0) } }
}

/// A diagram as a `tikzcd` block. It says what the board shows, with the places of labels and loops that its layout chose.
private struct DiagramLaTeX {
    private struct Place: Hashable { let row: Int, col: Int }

    private let board: MathBoard
    private let links: [DiagramLink]
    /// Of each object, without empty rows and columns.
    private let places: [Place]
    private let rows: Int
    private let cols: Int
    /// Of each link, how it gets around the objects in its way.
    private let bends: [TikzGrid.Bend]

    init(_ board: MathBoard) {
        let layout = DiagramDraft.Input(board, MathTypesetter())
        let (usedRows, usedCols) = (Set(layout.grid.cells.map(\.row)).sorted(), Set(layout.grid.cells.map(\.col)).sorted())
        self.board = board
        links = layout.links
        let places = layout.grid.cells.map { Place(row: usedRows.firstIndex(of: $0.row) ?? 0, col: usedCols.firstIndex(of: $0.col) ?? 0) }
        self.places = places
        (rows, cols) = (usedRows.count, usedCols.count)
        let grid = TikzGrid(rows: places.map(\.row), cols: places.map(\.col), sizes: layout.sizes, em: DiagramMetrics.objectType)
        bends = Self.bends(of: layout.links, on: board, grid)
    }

    func written() -> MathBoardLaTeX {
        let objects = board.objects.map { PaperLaTeX($0.latex)?.formula }
        let labels = links.map { $0.map.latex.isEmpty ? "" : PaperLaTeX($0.map.latex)?.formula }
        let flaws = zip(places, objects).filter { $0.1 == nil }.map { MathBoardLaTeX.Flaw.object(row: $0.0.row + 1, col: $0.0.col + 1) }
            + zip(links, labels).filter { $0.1 == nil }.map { flaw(on: $0.0) }
        guard flaws.isEmpty else { return MathBoardLaTeX(source: nil, flaws: flaws) }
        // Inside a diagram, the "&" of a matrix would start a new cell.
        let hasMatrix = (objects + labels).contains { $0?.replacing(#"\&"#, with: "").contains("&") ?? false }
        let next = hasMatrix ? #"\&"# : "&"
        let cells = zip(places, objects).enumerated().reduce(into: [Place: String]()) { cells, item in
            let (index, (place, object)) = item
            let arrows = links.indices.filter { links[$0].from == index }.map { arrow(links[$0], label: labels[$0] ?? "", bend: bends[$0]) }
            cells[place] = ([Self.cell(object ?? "")] + arrows).joined(separator: " ")
        }
        let grid = (0 ..< rows).map { row in "  " + Self.joined((0 ..< cols).map { cells[Place(row: row, col: $0)] ?? "" }, by: next) }
        let lines = [
            #"% Needs \usepackage{tikz-cd}"#, #"\begin{tikzcd}"# + (hasMatrix ? #"[ampersand replacement=\&]"# : ""),
            grid.joined(separator: " \\\\\n"), #"\end{tikzcd}"#,
        ]
        let losses = (board.objects.map(\.latex) + links.map(\.map.latex)).flatMap { PaperLaTeX.losses(in: $0) }
        return MathBoardLaTeX(source: lines.joined(separator: "\n"), flaws: [], losses: .each(of: losses))
    }

    private func flaw(on link: DiagramLink) -> MathBoardLaTeX.Flaw {
        let (from, to) = (places[link.from], places[link.to])
        return .map(row: from.row + 1, col: from.col + 1, toRow: to.row + 1, toCol: to.col + 1)
    }

    private static func joined(_ cells: [String], by separator: String) -> String {
        cells.enumerated().flatMap { index, cell in (index > 0 ? [separator] : []) + (cell.isEmpty ? [] : [cell]) }.joined(separator: " ")
    }

    /// A bracket at the start of a row would be read as the distance to it.
    private static func cell(_ formula: String) -> String { formula.hasPrefix("[") ? "{}" + formula : formula }

    // MARK: Bends

    /// In degrees, close to what the board draws, and more where an object is in the way.
    private static func bends(of links: [DiagramLink], on board: MathBoard, _ grid: TikzGrid) -> [TikzGrid.Bend] {
        let leans = leans(of: links, on: board)
        return links.indices.map { index in
            let link = links[index]
            let asked = TikzGrid.Bend(degrees: link.map.bend.signum() * [0, 30, 45, 60][min(abs(link.map.bend), 3)])
            guard link.path == .direct else { return asked }
            // Maps that share a path go to the same side of it.
            let shared = links.indices.filter { links[$0].pair == link.pair && links[$0].path == .direct }
            let lean = shared.map { leans[$0] * links[$0].way }.reduce(0, +)
            let side = asked.degrees != 0 ? CGFloat(asked.degrees) : lean == 0 ? link.side : lean * link.way
            return grid.bend(from: link.from, to: link.to, asked: asked, isLeft: side > 0)
        }
    }

    /// To which side of its straight line the board leads each arrow: more than 0 is left, and 0 is straight.
    private static func leans(of links: [DiagramLink], on board: MathBoard) -> [CGFloat] {
        let arrows = DiagramLayout.layout(board, in: CGSize(width: 900, height: 560)).arrows
        guard arrows.count == links.count else { return links.map { _ in 0 } }
        return arrows.map { arrow in
            guard let start = arrow.route.points.first, let end = arrow.route.points.last else { return 0 }
            let lean = (arrow.route.point(at: arrow.route.length / 2) - start).dot((end - start).unit.turnedLeft)
            return abs(lean) > DiagramMetrics.labelGap * 0.5 ? lean : 0
        }
    }

    // MARK: Arrows

    private func arrow(_ link: DiagramLink, label: String, bend: TikzGrid.Bend) -> String {
        let hasLabel = link.label != nil
        // "\cong" as a label is a wave on the board too, but it is what was read. A typed "~" is a blank in LaTeX.
        let sign = hasLabel || label.isEmpty || label == #"\ "# ? DiagramLinker.sign : label
        let options = [direction(of: link)] + Self.style(of: link.map.kind) + Self.path(of: link, bend: bend)
            + (hasLabel ? [Self.quoted(label, isLeft: link.side > 0)] : [])
            // The wave of an isomorphism goes on the side that the label leaves free.
            + (link.sign != nil ? [Self.quoted(sign, isLeft: (link.side > 0) != hasLabel)] : [])
        return #"\arrow[\#(options.filter { !$0.isEmpty }.joined(separator: ", "))]"#
    }

    private func direction(of link: DiagramLink) -> String {
        let (from, to) = (places[link.from], places[link.to])
        func steps(_ count: Int, _ forward: String, _ back: String) -> String { String(repeating: count > 0 ? forward : back, count: abs(count)) }
        return steps(to.row - from.row, "d", "u") + steps(to.col - from.col, "r", "l")
    }

    private static func style(of kind: MapKind) -> [String] {
        switch kind {
        case .plain, .iso: return []
        case .mono: return ["tail"]
        case .epi: return ["two heads"]
        case .dashed: return ["dashed"]
        case .equal: return ["equal"]
        }
    }

    private static func path(of link: DiagramLink, bend: TikzGrid.Bend) -> [String] {
        switch link.path {
        case let .loop(side, level):
            let name = [LoopSide.top: "above", .bottom: "below", .left: "left", .right: "right"][side] ?? "above"
            return ["loop \(name)"] + (level > 0 ? ["looseness=\(8 + 4 * level)"] : [])
        // Out to the right, back between the rows, and in from the left.
        case .connecting: return ["out=0", "in=180", "looseness=2"]
        case .direct: return written(bend) + shift(link)
        }
    }

    /// TikZ bends by 30 degrees when it gets no number.
    private static func written(_ bend: TikzGrid.Bend) -> [String] {
        guard bend.degrees != 0 else { return [] }
        let turn = "bend " + (bend.degrees > 0 ? "left" : "right") + (abs(bend.degrees) == 30 ? "" : "=\(abs(bend.degrees))")
        return [turn] + (bend.looseness == 1 ? [] : ["looseness=" + String(format: "%g", bend.looseness)])
    }

    /// Maps that share a path run side by side.
    private static func shift(_ link: DiagramLink) -> [String] {
        let steps = Int(link.way) * (link.lanes - 1 - 2 * link.lane)
        guard steps != 0 else { return [] }
        return ["shift " + (steps > 0 ? "left" : "right") + (abs(steps) == 1 ? "" : "=\(abs(steps))")]
    }

    /// tikz-cd puts a label on the left of the arrow, and one with a prime on the right.
    private static func quoted(_ label: String, isLeft: Bool) -> String {
        let isPlain = !label.contains { ",=\"[]".contains($0) }
        return "\"" + (isPlain ? label : "{\(label)}") + "\"" + (isLeft ? "" : "'")
    }
}
