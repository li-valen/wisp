import CoreGraphics
import WispMath
import XCTest
@testable import WispCanvas

/// Labels as plain boxes with a width that is easy to predict.
struct BoxTypesetter: DiagramTypesetter {
    var letter: CGFloat = 12
    var height: CGFloat = 24

    func measure(_ latex: String, as role: DiagramTextRole) -> DiagramLabelSize {
        // The wave is wide and flat, unlike any letter.
        guard role != .sign else { return DiagramLabelSize(width: 13, ascent: 2, descent: 2) }
        let zoom: CGFloat = role == .object ? 1 : 0.65
        return DiagramLabelSize(
            width: CGFloat(MathRenderer.readable(latex).count) * letter * zoom, ascent: height * zoom * 0.55, descent: height * zoom * 0.45
        )
    }
}

struct DiagramRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension CGRect {
    var midpoint: CGPoint { CGPoint(x: midX, y: midY) }

    func gap(to point: CGPoint) -> CGFloat {
        hypot(max(minX - point.x, 0, point.x - maxX), max(minY - point.y, 0, point.y - maxY))
    }
}

extension LaidOutDiagram {
    subscript(id: String) -> CGRect { objects.first { $0.id == id }?.frame ?? .null }

    /// The math axis of an object that `BoxTypesetter` measured.
    func axis(_ id: String) -> CGFloat { self[id].minY + self[id].height * 0.55 }

    func arrow(_ from: String, _ to: String, _ latex: String? = nil) throws -> Arrow {
        try XCTUnwrap(arrows.first { $0.id.from == from && $0.id.to == to && (latex == nil || $0.id.latex == latex) })
    }
}

extension LaidOutDiagram.Arrow {
    /// The center line, about a point apart. Written here on purpose: the checks should not trust the code they check.
    var samples: [CGPoint] {
        zip(route.points, route.points.dropFirst()).flatMap { a, b -> [CGPoint] in
            let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y).rounded(.up)))
            return (0 ... steps).map { step in
                let part = CGFloat(step) / CGFloat(steps)
                return CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
            }
        }
    }

    var start: CGPoint { route.points[0] }
    var end: CGPoint { route.points[route.points.count - 1] }
    var middle: CGPoint { samples[samples.count / 2] }
}

/// Everything that must hold for any diagram at any moment of its stream.
func assertSound(_ board: LaidOutDiagram, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
    let problems = problems(in: board)
    XCTAssertTrue(problems.isEmpty, "\(name): \(problems.prefix(4).joined(separator: "; "))", file: file, line: line)
}

func problems(in board: LaidOutDiagram) -> [String] {
    objectProblems(board) + board.arrows.flatMap { arrowProblems($0, board) } + labelProblems(board) + faceProblems(board)
}

private func objectProblems(_ board: LaidOutDiagram) -> [String] {
    let page = CGRect(origin: .zero, size: board.size).insetBy(dx: -0.5, dy: -0.5)
    let outside = board.objects.filter { !page.contains($0.frame) }.map { "\($0.id) is outside" }
    let pairs = board.objects.indices.flatMap { i in board.objects.indices.dropFirst(i + 1).map { (board.objects[i], board.objects[$0]) } }
    return outside + pairs.filter { $0.frame.insetBy(dx: 0.5, dy: 0.5).intersects($1.frame) }.map { "\($0.id) overlaps \($1.id)" }
}

private func arrowProblems(_ arrow: LaidOutDiagram.Arrow, _ board: LaidOutDiagram) -> [String] {
    let page = CGRect(origin: .zero, size: board.size).insetBy(dx: -0.5, dy: -0.5)
    let name = "\(arrow.id.from)>\(arrow.id.to)"
    let samples = arrow.samples
    guard samples.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return ["\(name) is not finite"] }
    var problems = samples.allSatisfy(page.contains) ? [] : ["\(name) leaves the board"]
    for sign in board.arrows.compactMap(\.sign) where samples.contains(where: { sign.gap(to: $0) < 1.4 * board.scale }) {
        problems.append("\(name) touches a wave")
    }
    for object in board.objects {
        let nearest = samples.map(object.frame.gap(to:)).min() ?? 0
        if nearest < 4 * board.scale { problems.append("\(name) is \(nearest / board.scale) from \(object.id)") }
    }
    for (id, tip) in [(arrow.id.from, arrow.start), (arrow.id.to, arrow.end)] {
        let distance = board[id].gap(to: tip) / board.scale
        if distance > 22 { problems.append("\(name) stops \(distance) short of \(id)") }
    }
    if arrow.route.length < 20 * board.scale { problems.append("\(name) is only \(arrow.route.length / board.scale) long") }
    return problems
}

private func labelProblems(_ board: LaidOutDiagram) -> [String] {
    let page = CGRect(origin: .zero, size: board.size).insetBy(dx: -0.5, dy: -0.5)
    let labels = board.arrows.compactMap { arrow in arrow.label.map { (arrow, $0.frame) } }
    var problems: [String] = []
    for (index, (arrow, frame)) in labels.enumerated() {
        let name = "label \(arrow.id.latex)"
        if !page.contains(frame) { problems.append("\(name) is outside") }
        for other in board.arrows where other.samples.contains(where: { frame.gap(to: $0) < 2.4 * board.scale }) {
            problems.append("\(name) touches \(other.id.from)>\(other.id.to)")
        }
        for object in board.objects where object.frame.intersects(frame) { problems.append("\(name) is on \(object.id)") }
        for (other, taken) in labels.dropFirst(index + 1) where taken.intersects(frame) {
            problems.append("\(name) is on label \(other.id.latex)")
        }
    }
    return problems
}

private func faceProblems(_ board: LaidOutDiagram) -> [String] {
    board.faces.flatMap { face -> [String] in
        guard let badge = face.badge else { return [] }
        let hits = board.arrows.filter { $0.samples.contains { hypot($0.x - badge.center.x, $0.y - badge.center.y) < badge.radius } }
        let frames = board.objects.map(\.frame) + board.arrows.compactMap(\.label?.frame)
        return hits.map { "badge touches \($0.id.from)>\($0.id.to)" }
            + (frames.contains { $0.gap(to: badge.center) < badge.radius } ? ["badge covers a label"] : [])
    }
}
