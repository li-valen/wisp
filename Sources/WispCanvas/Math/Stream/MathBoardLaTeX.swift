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

    public init(source: String?, flaws: [Flaw]) {
        self.source = source
        self.flaws = flaws
    }
}

extension LiveBoard {
    /// Nil for a board that shows no lines of math and no diagram.
    public var latex: MathBoardLaTeX? {
        switch content {
        case .ink: return nil
        case .lines: return LinesLaTeX(math.lines).written()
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

        init?(_ line: MathBoard.Line) {
            guard let paper = PaperLaTeX(line.latex), let reason = PaperLaTeX.words(line.note) else { return nil }
            (number, self.paper, self.reason) = (line.number, paper, reason)
        }

        /// A line without a relation starts where the others have theirs.
        var row: String {
            let formula = paper.tail.isEmpty ? "& " + paper.formula : paper.lead.isEmpty ? "&" + paper.tail : paper.lead + " &" + paper.tail
            return "  " + formula + (reason.isEmpty ? "" : #" && \text{\#(reason)}"#)
        }
    }

    private let lines: [MathBoard.Line]
    private let written_: [Line?]

    init(_ lines: [MathBoard.Line]) {
        self.lines = lines
        written_ = lines.map(Line.init)
    }

    func written() -> MathBoardLaTeX {
        let wrong = lines.indices.filter { written_[$0] == nil }
        let good = written_.compactMap { $0 }
        let flaws = wrong.map { MathBoardLaTeX.Flaw.line(lines[$0].number) }
        guard !good.isEmpty, !wrong.contains(where: isInDerivation) else { return MathBoardLaTeX(source: nil, flaws: flaws) }
        let block = [#"\begin{align*}"#, good.map(\.row).joined(separator: " \\\\\n"), #"\end{align*}"#].joined(separator: "\n")
        return MathBoardLaTeX(source: good.count == 1 ? good[0].paper.formula : block, flaws: flaws)
    }

    /// Whether a line carries on the one above it, or the one below carries on this one.
    private func isInDerivation(_ index: Int) -> Bool { (index > 0 && continues(index)) || (index + 1 < lines.count && continues(index + 1)) }

    private func continues(_ index: Int) -> Bool { written_[index]?.paper.continues ?? PaperLaTeX.seemsToContinue(lines[index].latex) }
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

    init(_ board: MathBoard) {
        let layout = DiagramDraft.Input(board, MathTypesetter())
        let (usedRows, usedCols) = (Set(layout.grid.cells.map(\.row)).sorted(), Set(layout.grid.cells.map(\.col)).sorted())
        self.board = board
        links = layout.links
        places = layout.grid.cells.map { Place(row: usedRows.firstIndex(of: $0.row) ?? 0, col: usedCols.firstIndex(of: $0.col) ?? 0) }
        (rows, cols) = (usedRows.count, usedCols.count)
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
            let arrows = zip(links, labels).filter { $0.0.from == index }.map { arrow($0.0, label: $0.1 ?? "") }
            cells[place] = ([Self.cell(object ?? "")] + arrows).joined(separator: " ")
        }
        let grid = (0 ..< rows).map { row in "  " + Self.joined((0 ..< cols).map { cells[Place(row: row, col: $0)] ?? "" }, by: next) }
        let lines = [
            #"% Needs \usepackage{tikz-cd}"#, #"\begin{tikzcd}"# + (hasMatrix ? #"[ampersand replacement=\&]"# : ""),
            grid.joined(separator: " \\\\\n"), #"\end{tikzcd}"#,
        ]
        return MathBoardLaTeX(source: lines.joined(separator: "\n"), flaws: [])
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

    // MARK: Arrows

    private func arrow(_ link: DiagramLink, label: String) -> String {
        let hasLabel = link.label != nil
        let options = [direction(of: link)] + Self.style(of: link.map.kind) + Self.path(of: link)
            + (hasLabel ? [Self.quoted(label, isLeft: link.side > 0)] : [])
            // The wave of an isomorphism goes on the side that the label leaves free.
            + (link.sign != nil ? [Self.quoted(DiagramLinker.sign, isLeft: (link.side > 0) != hasLabel)] : [])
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

    private static func path(of link: DiagramLink) -> [String] {
        switch link.path {
        case let .loop(side, level):
            let name = [LoopSide.top: "above", .bottom: "below", .left: "left", .right: "right"][side] ?? "above"
            return ["loop \(name)"] + (level > 0 ? ["looseness=\(8 + 4 * level)"] : [])
        // Out to the right, back between the rows, and in from the left.
        case .connecting: return ["out=0", "in=180", "looseness=2"]
        case .direct: return bend(link.map.bend) + shift(link)
        }
    }

    /// In degrees, close to what the board draws. TikZ bends by 30 when it gets no number.
    private static func bend(_ amount: Int) -> [String] {
        guard amount != 0 else { return [] }
        return ["bend " + (amount > 0 ? "left" : "right") + (abs(amount) == 1 ? "" : "=\(abs(amount) == 2 ? 45 : 60)")]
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
