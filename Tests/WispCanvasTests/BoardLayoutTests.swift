import CoreGraphics
import XCTest
import WispCanvas

final class BoardLayoutTests: XCTestCase {
    private let wide = CGSize(width: 900, height: 560)

    // MARK: Soundness: no overlap, inside the bounds, ends on borders, nothing drawn through anything else

    func testEveryFixtureIsSoundAtEverySize() {
        let sizes = [wide, CGSize(width: 380, height: 640), CGSize(width: 1400, height: 420)]
        for (name, board) in Fixtures.all {
            for size in sizes {
                assertSound(layout(board, in: size), "\(name) in \(size)")
            }
        }
    }

    func testRandomBoardsAreSound() {
        var random = SeededRandom(seed: 7)
        for round in 0 ..< 240 {
            let board = Fixtures.random(using: &random, kind: round % 4 == 0 ? .tree : .flow)
            let size = CGSize(width: .random(in: 320 ... 1500, using: &random), height: .random(in: 300 ... 900, using: &random))
            assertSound(layout(board, in: size), "random \(round)")
        }
    }

    func testRandomRingsAndTimelinesAreSound() {
        var random = SeededRandom(seed: 21)
        for round in 0 ..< 60 {
            let board = Fixtures.random(using: &random, kind: round % 2 == 0 ? .cycle : .timeline, nodes: 2 ... 12)
            assertSound(layout(board, in: wide), "\(board.kind) \(round)")
        }
    }

    func testEveryPrefixOfAStreamIsSound() {
        for (name, board) in Fixtures.all {
            for (count, prefix) in board.prefixes.enumerated() {
                assertSound(layout(prefix, in: wide), "\(name) after \(count) lines")
            }
        }
    }

    // MARK: Flow and tree

    func testFlowRunsAcrossAWideBoardAndDownATallOne() {
        let board = Board(.flow, "a>b b>c")
        let across = layout(board, in: wide)
        let down = layout(board, in: CGSize(width: 400, height: 800))
        XCTAssertLessThan(across["a"].maxX, across["b"].minX)
        XCTAssertLessThan(across["b"].maxX, across["c"].minX)
        XCTAssertLessThan(down["a"].maxY, down["b"].minY)
        XCTAssertLessThan(down["b"].maxY, down["c"].minY)
    }

    func testPlainChainIsPerfectlyStraight() {
        let laidOut = layout(Board(.flow, "a>b b>c c>d"), in: wide)
        XCTAssertEqual(laidOut.nodes.count, 4)
        for edge in laidOut.edges {
            XCTAssertTrue(edge.curve.points().allSatisfy { abs($0.y - edge.curve.start.y) < 0.01 })
        }
    }

    func testChainStaysStraightWhenAnEdgeSkipsAhead() {
        let laidOut = layout(Board(.flow, "a>b b>c c>d a>d"), in: wide)
        XCTAssertEqual(laidOut["a"].midY, laidOut["b"].midY, accuracy: 0.5)
        XCTAssertEqual(laidOut["c"].midY, laidOut["d"].midY, accuracy: 0.5)
    }

    func testParentSitsOverTheMiddleOfItsChildren() {
        let laidOut = layout(Board(.tree, "root>a root>b root>c a>d a>e"), in: wide)
        XCTAssertEqual(laidOut["root"].midX, laidOut["b"].midX, accuracy: 1)
        XCTAssertEqual(laidOut["a"].midX, (laidOut["d"].midX + laidOut["e"].midX) / 2, accuracy: 1)
        XCTAssertLessThan(laidOut["root"].maxY, laidOut["a"].minY)
    }

    func testAvoidableCrossingsAreRemoved() {
        for lines in ["a>c a>d b>c2 b>d2 a>e", "a>x b>y a>z b>w c>x2", "r>a r>b a>q b>p a>s b>t", "a>d b>c a>e b>f"] {
            XCTAssertEqual(layout(Board(.flow, lines), in: wide).crossings, 0, lines)
        }
    }

    func testBackEdgePointsAtItsTarget() {
        let laidOut = layout(Board(.flow, "a>b b>c c>a:retry"), in: wide)
        let back = laidOut.edges[2]
        XCTAssertEqual(back.to, "a")
        XCTAssertEqual(laidOut.nodes[0].distance(to: back.curve.end), 0, accuracy: 0.5)
        XCTAssertLessThan(back.curve.end.x, back.curve.start.x)
        XCTAssertNotNil(back.label)
    }

    func testDisconnectedPartsSitApart() {
        let laidOut = layout(Board(.flow, "a>b c>d"), in: wide)
        XCTAssertEqual(laidOut["a"].minX, laidOut["c"].minX, accuracy: 60)
        XCTAssertGreaterThan(laidOut["c"].minY, laidOut["a"].maxY)
    }

    func testGroupHoldsItsMembersAndNobodyElse() {
        for size in [wide, CGSize(width: 420, height: 900)] {
            let laidOut = layout(Fixtures.grouped, in: size)
            XCTAssertEqual(laidOut.groups.map(\.id), ["back", "store"])
            XCTAssertEqual(laidOut.nodes.filter { $0.groupID == "back" }.map(\.id), ["api", "auth", "jobs"])
            XCTAssertFalse(laidOut.groups[0].frame.intersects(laidOut.groups[1].frame))
        }
    }

    // MARK: Stability

    func testNodesStayPutWhileAFlowGrows() {
        let board = Board(.flow, "a>b b>c c>d")
        let before = layout(Board(.flow, "a>b b>c"), in: wide)
        let after = layout(board, in: wide)
        for id in ["a", "b", "c"] { XCTAssertEqual(before[id], after[id], id) }
    }

    func testNodeDoesNotMoveWhenItsEdgeArrives() {
        let waiting = Board(.flow, "a>b").applying(.node(id: "c", text: "node c"))
        let joined = waiting.applying(.edge(from: "b", to: "c"))
        XCTAssertEqual(layout(waiting, in: wide).nodes, layout(joined, in: wide).nodes)
    }

    func testNeighborsNeverSwapWhileAFixtureStreams() {
        for (name, board) in Fixtures.all where board.kind == .flow || board.kind == .tree {
            let steps = board.prefixes.map { layout($0, in: wide) }
            let swaps = zip(steps, steps.dropFirst()).reduce(0) { $0 + $1.0.swaps(in: $1.1) }
            // Every swap in the dense board saves a crossing.
            XCTAssertLessThanOrEqual(swaps, name == "dense" ? 4 : 0, name)
        }
    }

    func testSameBoardGivesTheSameLayout() {
        XCTAssertEqual(layout(Fixtures.service, in: wide), layout(Fixtures.service, in: wide))
    }

    func testLongFlowFoldsInsteadOfShrinking() {
        let steps = Board(.flow, "a>b b>c c>d d>e e>f f>g:then g>h h>i").prefixes.map { layout($0, in: wide) }
        XCTAssertTrue(steps.allSatisfy { $0.scale == 1 })
        for (old, new) in zip(steps, steps.dropFirst()) {
            XCTAssertTrue(old.nodes.allSatisfy { abs($0.frame.minX - new[$0.id].minX) < 0.01 || $0.id == old.nodes.last?.id })
        }
        XCTAssertGreaterThan(steps[steps.count - 1]["i"].minY, steps[steps.count - 1]["a"].maxY)
    }

    // MARK: Ring, timeline, columns, charts

    func testRingRunsClockwiseFromTheTop() {
        let laidOut = layout(Board(.cycle, "a>b b>c c>d d>a"), in: wide)
        XCTAssertLessThan(laidOut["a"].midY, laidOut["b"].midY)
        XCTAssertGreaterThan(laidOut["b"].midX, laidOut["d"].midX)
        XCTAssertGreaterThan(laidOut["c"].midY, laidOut["b"].midY)
        XCTAssertEqual(laidOut["a"].midX, laidOut["c"].midX, accuracy: 0.5)
    }

    func testTimelineIsEvenAndGrowsWithoutMovingThePast() throws {
        let events = (1 ... 6).map { Board.Node(id: "e\($0)", text: "Event number \($0)") }
        let long = layout(Board(kind: .timeline, nodes: events), in: wide)
        let short = layout(Board(kind: .timeline, nodes: Array(events.prefix(4))), in: wide)
        let ticks = try XCTUnwrap(long.timeline).ticks.map(\.center.x)
        let steps = zip(ticks, ticks.dropFirst()).map { $1 - $0 }
        XCTAssertTrue(steps.allSatisfy { abs($0 - steps[0]) < 0.01 && $0 > 0 })
        XCTAssertEqual(Array(long.nodes.prefix(4)), short.nodes)
    }

    func testCompareColumnsShareWidthsAndRows() {
        let laidOut = layout(Fixtures.compare, in: wide)
        XCTAssertEqual(Set(laidOut.columns.map(\.frame.width)).count, 1)
        XCTAssertEqual(laidOut.columns[0].items[1].frame.minY, laidOut.columns[1].items[1].frame.minY)
    }

    func testBarsAreProportionalAndNegativesRunTheOtherWay() {
        let values = [40.0, 20, -10]
        let bars = values.enumerated().map { Board.Bar(label: "row \($0)", value: $1) }
        let laidOut = layout(Board(kind: .chart, bars: bars), in: wide).bars
        XCTAssertEqual(laidOut[0].frame.width, laidOut[1].frame.width * 2, accuracy: 0.01)
        XCTAssertEqual(laidOut[2].frame.maxX, laidOut[0].frame.minX, accuracy: 0.01)
        XCTAssertEqual(laidOut.map(\.valueLabel.text), ["40", "20", "-10"])
    }

    func testDotsKeepTheirOrderOnBothAxes() throws {
        let plot = try XCTUnwrap(layout(Fixtures.dots, in: wide).plot)
        XCTAssertLessThan(plot.dots[0].center.x, plot.dots[1].center.x)
        XCTAssertGreaterThan(plot.dots[0].center.y, plot.dots[1].center.y)
        XCTAssertTrue(plot.dots.allSatisfy { plot.frame.contains($0.center) })
    }

    // MARK: Odd input and speed

    func testOddInputIsTolerated() {
        XCTAssertTrue(layout(Board(), in: wide).nodes.isEmpty)
        XCTAssertTrue(layout(Fixtures.service, in: .zero).nodes.isEmpty)
        assertSound(layout(Fixtures.service, in: CGSize(width: 40, height: 30)), "tiny")
        let broken = BoardLayout.layout(Fixtures.service, in: wide) { _, _, _ in CGSize(width: CGFloat.nan, height: -4) }
        assertSound(broken, "broken measure")
        XCTAssertEqual(layout(Board(.chart, "a>b"), in: wide).nodes.count, 2)
    }

    func testCenteringMovesEverythingTogether() {
        let laidOut = layout(Fixtures.service, in: wide)
        let centered = laidOut.centered()
        assertSound(centered, "centered")
        XCTAssertEqual(centered.contentBounds.midX, wide.width / 2, accuracy: 0.5)
        XCTAssertEqual(centered.nodes.map(\.frame.size), laidOut.nodes.map(\.frame.size))
    }

    func testFortyNodesTakeUnderFourMilliseconds() throws {
        #if DEBUG
        throw XCTSkip("Speed is checked in release: swift test -c release")
        #else
        var random = SeededRandom(seed: 3)
        for kind in [BoardKind.flow, .tree, .cycle, .timeline] {
            let board = Fixtures.random(using: &random, kind: kind, nodes: 40 ... 40)
            let times = (0 ..< 40).map { _ in
                ContinuousClock().measure { _ = layout(board, in: wide) }
            }.sorted()
            print("\(kind), 40 nodes, \(board.edges.count) edges: median \(times[20])")
            XCTAssertLessThan(times[20], .milliseconds(4), "\(kind)")
        }
        #endif
    }
}

// MARK: - Soundness

private extension BoardLayoutTests {
    func assertSound(_ board: LaidOutBoard, _ name: String, line: UInt = #line) {
        let problems = board.overlaps + board.strays + board.looseEnds + board.collisions + board.coveredLabels + board.intruders
        XCTAssertTrue(problems.isEmpty, "\(name): \(problems.prefix(4))", line: line)
    }
}

/// Every check returns a list of problems in words.
private extension LaidOutBoard {
    subscript(id: String) -> CGRect { nodes.first { $0.id == id }?.frame ?? .null }

    var labels: [Label] {
        edges.compactMap(\.label) + groups.compactMap(\.title) + (title.map { [$0] } ?? []) + bars.flatMap { [$0.label, $0.valueLabel] }
            + (plot?.dots.compactMap(\.label) ?? [])
    }

    var overlaps: [String] {
        nodes.indices.flatMap { i in
            nodes[(i + 1)...].filter { $0.frame.insetBy(dx: 0.5, dy: 0.5).intersects(nodes[i].frame) }.map { "\(nodes[i].id) overlaps \($0.id)" }
        }
    }

    var strays: [String] {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
        let items = columns.flatMap { $0.items.map(\.frame) + [$0.frame] }
        let frames = nodes.map(\.frame) + groups.map(\.frame) + labels.map(\.frame) + bars.map(\.frame) + items
        return frames.filter { !bounds.contains($0) }.map { "\($0) is outside" }
            + edges.filter { !$0.curve.points().allSatisfy(bounds.contains) }.map { "line \($0.id) is outside" }
    }

    var looseEnds: [String] {
        edges.filter { edge in
            guard let from = nodes.first(where: { $0.id == edge.from }), let to = nodes.first(where: { $0.id == edge.to }) else { return true }
            guard let timeline else { return abs(from.distance(to: edge.curve.start)) > 0.6 || abs(to.distance(to: edge.curve.end)) > 0.6 }
            return [(edge.from, edge.curve.start), (edge.to, edge.curve.end)].contains { id, point in
                let dot = timeline.ticks.first { $0.id == id }?.center ?? .zero
                return abs(hypot(dot.x - point.x, dot.y - point.y) - timeline.tickRadius) > 0.6
            }
        }.map { "\($0.id) misses a border" }
    }

    var collisions: [String] {
        edges.flatMap { edge in
            let points = edge.curve.points(perSegment: 24)
            return nodes.filter { node in points.contains { node.distance(to: $0) < -1 } }.map { "\(edge.id) runs through \($0.id)" }
        }
    }

    var coveredLabels: [String] {
        let lines = edges.flatMap { $0.curve.points(perSegment: 24) }
        return labels.indices.flatMap { i -> [String] in
            let frame = labels[i].frame.insetBy(dx: 0.5, dy: 0.5)
            let hits = lines.contains(where: frame.contains) || nodes.contains { $0.frame.intersects(frame) && $0.distance(to: frame) < 0 }
            let twins = labels[(i + 1)...].filter { $0.frame.intersects(frame) }
            return (hits ? ["label \(labels[i].text) is covered"] : []) + twins.map { "labels \(labels[i].text) and \($0.text) overlap" }
        }
    }

    var intruders: [String] {
        groups.flatMap { group in
            nodes.filter { $0.groupID != group.id && $0.frame.intersects(group.frame) }.map { "\($0.id) is inside \(group.id)" }
                + nodes.filter { $0.groupID == group.id && !group.frame.contains($0.frame) }.map { "\($0.id) is outside \(group.id)" }
        }
    }

    /// Pairs of lines that cross, leaving out those that share a node.
    var crossings: Int {
        edges.indices.reduce(0) { total, i in
            total + edges[(i + 1)...].filter { other in
                Set([edges[i].from, edges[i].to, other.from, other.to]).count == 4 && edges[i].curve.points().crosses(other.curve.points())
            }.count
        }
    }

    /// Nodes that share a row or a column in both boards but in the opposite order. Leaves out those still without a line.
    func swaps(in next: LaidOutBoard) -> Int {
        let nodes = nodes.filter { node in edges.contains { $0.from == node.id || $0.to == node.id } }
        return nodes.indices.reduce(0) { total, i in
            total + nodes[(i + 1)...].filter { other in
                let (a, b, c, d) = (nodes[i].frame, other.frame, next[nodes[i].id], next[other.id])
                let sharesColumn = a.minX < b.midX && b.midX < a.maxX && c.minX < d.midX && d.midX < c.maxX
                let sharesRow = a.minY < b.midY && b.midY < a.maxY && c.minY < d.midY && d.midY < c.maxY
                return (sharesColumn && (a.midY < b.midY) != (c.midY < d.midY)) || (sharesRow && (a.midX < b.midX) != (c.midX < d.midX))
            }.count
        }
    }
}

private extension LaidOutBoard.Node {
    /// Distance to the border, worked out apart from the layout's own geometry. Negative inside.
    func distance(to point: CGPoint) -> CGFloat {
        let (x, y) = (abs(point.x - frame.midX), abs(point.y - frame.midY))
        let (halfWidth, halfHeight) = (frame.width / 2, frame.height / 2)
        switch shape {
        case .diamond:
            return (x / halfWidth + y / halfHeight - 1) * halfWidth * halfHeight / hypot(halfWidth, halfHeight)
        case let .rounded(radius):
            let (dx, dy) = (x - halfWidth + radius, y - halfHeight + radius)
            return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - radius
        }
    }

    /// The nearest a rectangle comes, tried on a grid.
    func distance(to rect: CGRect) -> CGFloat {
        (0 ... 100).map { distance(to: CGPoint(x: rect.minX + rect.width * CGFloat($0 % 10) / 9, y: rect.minY + rect.height * CGFloat($0 / 10) / 10)) }.min() ?? 0
    }
}

private extension [CGPoint] {
    func crosses(_ other: [CGPoint]) -> Bool {
        func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Bool { (b.x - a.x) * (c.y - a.y) > (b.y - a.y) * (c.x - a.x) }
        return zip(self, dropFirst()).contains { a, b in
            zip(other, other.dropFirst()).contains { c, d in side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b) }
        }
    }
}

// MARK: - Boards to lay out

/// Seven points a letter, 17 a line.
private func layout(_ board: Board, in size: CGSize) -> LaidOutBoard {
    BoardLayout.layout(board, in: size) { text, _, width in
        let full = CGFloat(text.count) * 7
        return CGSize(width: min(full, width), height: 17 * max(1, (full / width).rounded(.up)))
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (seed ^ (seed >> 29)) &* 0x9E37_79B9_7F4A_7C15
    }
}

private extension Board {
    /// "a>b b>c:not_yet" makes nodes as they are first named. A name that ends in ? is a decision.
    init(_ kind: BoardKind, _ lines: String, title: String = "", groups: [Group] = []) {
        self = lines.split(separator: " ").reduce(Board(kind: kind, title: title, groups: groups)) { board, line in
            let parts = line.split(separator: ":")
            let ends = parts[0].split(separator: ">").map(String.init)
            let nodes = ends.filter { id in !board.nodes.contains { $0.id == id } }.map { id in
                DrawCommand.node(id: id, text: id.hasSuffix("?") ? "Is it \(id)" : "node \(id)", kind: id.hasSuffix("?") ? .decision : .step)
            }
            let label = parts.count > 1 ? parts[1].replacingOccurrences(of: "_", with: " ") : ""
            let edge = ends.count > 1 ? [DrawCommand.edge(from: ends[0], to: ends[1], label: label)] : []
            return (nodes + edge).reduce(board) { $0.applying($1) }
        }
    }

    /// The board after each line of the stream that made it, with an edge sent as soon as both its ends are there.
    var prefixes: [Board] {
        let commands = nodes.indices.flatMap { i -> [DrawCommand] in
            let known = Set(nodes[...i].map(\.id))
            let new = drawableEdges.filter { known.contains($0.from) && known.contains($0.to) && [$0.from, $0.to].contains(nodes[i].id) }
            return [.node(id: nodes[i].id, text: nodes[i].text, kind: nodes[i].kind)] + new.map { .edge(from: $0.from, to: $0.to, label: $0.label) }
        }
        return commands.reduce(into: [Board(kind: kind, title: title, groups: groups)]) { $0.append($0[$0.count - 1].applying($1)) }
    }
}

private enum Fixtures {
    static let service = Board(.flow, "open>known? known?>home:yes known?>signup:no signup>verify verify>home home>done", title: "Signing in")
    static let grouped = Board(
        .flow, "app>api api>auth api>jobs auth>users:reads jobs>queue queue>app:done app>log", title: "Service map",
        groups: [.init(id: "back", title: "Back end", members: ["api", "auth", "jobs"]), .init(id: "store", title: "Storage", members: ["users", "queue", "nobody"])]
    )
    static let compare = Board(kind: .compare, title: "Rent or buy", columns: [
        .init(title: "Rent", items: ["Move whenever you like", "No repairs to pay for, the owner does every one of them", "Never yours"]),
        .init(title: "Buy", items: ["Builds equity", "You fix the roof"]),
    ])
    static let dots = Board(kind: .chart, dots: [.init(label: "low", x: 1, y: 2), .init(label: "high", x: 4, y: 9), .init(label: "mid", x: 4.1, y: 8.8)])
    static let all: [(String, Board)] = [
        ("service", service), ("grouped", grouped), ("compare", compare), ("dots", dots),
        ("tree", Board(.tree, "ceo>cto ceo>cfo ceo>coo cto>web cto>ios cto>infra cfo>books coo>ops coo>people", title: "Who runs what")),
        ("retry", Board(.flow, "try>ok? ok?>ship:yes ok?>fix:not_yet fix>try:again fix>fix:keep_at_it ship>try", title: "Ship it")),
        ("dense", Board(.flow, "a>d a>e b>d b>f c>e c>f d>g e>g f>h a>h g>i h>i c>i i>a")),
        ("parts", Board(.flow, "a>b b>c d>e f g>g:loop")), ("water", Board(.cycle, "sea>vapor:heat vapor>cloud:cools cloud>rain rain>sea cloud>sea:snow sea>cloud")),
        ("history", Board(.timeline, "1957>1961:four_years 1961>1969 1969>1971 1957>1969:space_race 1971>1998 1969>1998:apart")),
        ("sales", Board(kind: .chart, title: "Sales", bars: [.init(label: "North", value: 1240), .init(label: "South", value: -310.5), .init(label: "Everywhere else", value: 88)])),
    ]

    static func random(using random: inout SeededRandom, kind: BoardKind, nodes: ClosedRange<Int> = 1 ... 24) -> Board {
        let count = Int.random(in: nodes, using: &random)
        let kinds = NodeKind.allCases
        let made = (0 ..< count).map { Board.Node(id: "n\($0)", text: String(repeating: "word ", count: .random(in: 1 ... 7, using: &random)), kind: kinds.randomElement(using: &random)!) }
        let edges = (0 ..< count * 3 / 2).map { i -> DrawCommand in
            let to = i < count ? i : Int.random(in: 0 ..< count, using: &random)
            let from = i < count ? max(0, i - .random(in: 0 ... 4, using: &random)) : Int.random(in: 0 ..< count, using: &random)
            return .edge(from: "n\(from)", to: "n\(to)", label: i % 4 == 0 ? "label \(i)" : "")
        }
        let groups = count > 6 && kind == .flow ? [Board.Group(id: "g", title: "A group", members: ["n1", "n2", "n4"]), .init(id: "h", title: "Other", members: ["n3", "n5"])] : []
        return edges.reduce(Board(kind: kind, title: "Random", nodes: made, groups: groups)) { $0.applying($1) }
    }
}
