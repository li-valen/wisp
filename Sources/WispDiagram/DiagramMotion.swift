import CoreGraphics
import Foundation

/// Something in a diagram that arrives on its own.
public enum DiagramPart: Hashable, Sendable {
    case title
    case object(String)
    case map(Diagram.Map.ID)
    case face(Set<String>)
}

/// How far each part has come in, from 0 to 1. Parts that are not listed are all the way in.
public struct DiagramProgress: Equatable, Sendable {
    public static let complete = DiagramProgress(entering: [:])
    private let entering: [DiagramPart: Double]

    public init(entering: [DiagramPart: Double]) { self.entering = entering }

    public subscript(part: DiagramPart) -> CGFloat { CGFloat(max(0, min(1, entering[part] ?? 1))) }
}

/// The object the voice is on. `part` runs from the previous one to this one.
struct DiagramFocus: Equatable, Sendable {
    let id: String?
    let previous: String?
    let part: CGFloat

    func strength(of object: String) -> CGFloat {
        (id == object ? part : 0) + (previous == object ? 1 - part : 0)
    }

    /// How far everything else has stepped back.
    var quiet: CGFloat { (id == nil ? 0 : part) + (previous == nil ? 0 : 1 - part) }
}

/// One moment of a diagram, ready to paint.
struct DiagramScene {
    let board: LaidOutDiagram
    let progress: DiagramProgress
    let focus: DiagramFocus
    let isReduced: Bool

    static func still(_ board: LaidOutDiagram, _ progress: DiagramProgress = .complete) -> DiagramScene {
        let focus = DiagramFocus(id: board.focusTarget, previous: board.focusTarget, part: 1)
        return DiagramScene(board: board, progress: progress, focus: focus, isReduced: false)
    }
}

/// Carries a diagram from one layout to the next, with the same timing as other boards. Immutable: every change makes a new
/// one, which starts from what is on the screen at that moment, so a fast stream never waits and nothing jumps.
struct DiagramMotion {
    static let entrance: TimeInterval = 0.26
    static let move: TimeInterval = 0.24

    private let from: LaidOutDiagram?
    private let to: LaidOutDiagram
    private let births: [DiagramPart: TimeInterval]
    private let changedAt: TimeInterval
    private let previousFocus: String?
    private let focusedAt: TimeInterval

    init(_ board: LaidOutDiagram, at now: TimeInterval) {
        self.init(
            from: nil, to: board, births: Dictionary(uniqueKeysWithValues: board.parts.map { ($0, now) }), changedAt: now,
            previousFocus: nil, focusedAt: now
        )
    }

    private init(
        from: LaidOutDiagram?, to: LaidOutDiagram, births: [DiagramPart: TimeInterval], changedAt: TimeInterval,
        previousFocus: String?, focusedAt: TimeInterval
    ) {
        self.from = from
        self.to = to
        self.births = births
        self.changedAt = changedAt
        self.previousFocus = previousFocus
        self.focusedAt = focusedAt
    }

    func advanced(to next: LaidOutDiagram, at now: TimeInterval) -> DiagramMotion {
        let known = Set(to.parts)
        guard next.title?.latex == to.title?.latex, known.isEmpty || next.parts.contains(where: known.contains) else {
            return DiagramMotion(next, at: now)
        }
        let births = next.parts.reduce(into: [DiagramPart: TimeInterval]()) { births, part in
            let birth = known.contains(part) ? self.births[part] : now
            if let birth, now - birth < Self.entrance { births[part] = birth }
        }
        let isFocusNew = next.focusTarget != to.focusTarget
        return DiagramMotion(
            from: shown(at: now), to: next, births: births, changedAt: now,
            previousFocus: isFocusNew ? to.focusTarget : previousFocus, focusedAt: isFocusNew ? now : focusedAt
        )
    }

    /// When everything has come to rest.
    var end: TimeInterval { max(changedAt, focusedAt) + max(Self.entrance, Self.move) }

    func scene(at now: TimeInterval, isReduced: Bool) -> DiagramScene {
        DiagramScene(
            board: isReduced ? to : shown(at: now),
            progress: DiagramProgress(entering: births.mapValues { (now - $0) / Self.entrance }),
            focus: DiagramFocus(
                id: to.focusTarget, previous: previousFocus, part: DiagramEase.out(CGFloat((now - focusedAt) / Self.move))
            ),
            isReduced: isReduced
        )
    }

    private func shown(at now: TimeInterval) -> LaidOutDiagram {
        let part = DiagramEase.inOut(CGFloat((now - changedAt) / Self.move))
        guard let from, part < 1 else { return to }
        return to.blended(from: from, part)
    }
}

extension LaidOutDiagram {
    var parts: [DiagramPart] {
        (title == nil ? [] : [.title]) + objects.map { .object($0.id) } + arrows.map { .map($0.id) } + faces.map { .face($0.id) }
    }

    /// This diagram on its way from an earlier layout. What was not there before is already in its final place.
    func blended(from old: LaidOutDiagram, _ part: CGFloat) -> LaidOutDiagram {
        let objectsBefore = Dictionary(old.objects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let arrowsBefore = Dictionary(old.arrows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let facesBefore = Dictionary(old.faces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return LaidOutDiagram(
            size: size, scale: old.scale + (scale - old.scale) * part, title: title,
            objects: objects.map { object in
                guard let before = objectsBefore[object.id] else { return object }
                return Object(id: object.id, latex: object.latex, frame: before.frame.blended(to: object.frame, part))
            },
            arrows: arrows.map { arrow in arrowsBefore[arrow.id].map { arrow.blended(from: $0, part) } ?? arrow },
            faces: faces.map { face in facesBefore[face.id].map { face.blended(from: $0, part) } ?? face },
            focusedID: focusedID
        )
    }
}

private extension LaidOutDiagram.Arrow {
    func blended(from old: Self, _ part: CGFloat) -> Self {
        let frame = label.map { new in old.label?.frame.blended(to: new.frame, part) ?? new.frame }
        let sign = tilde.map { new in
            old.tilde.map { LaidOutDiagram.Tilde(center: $0.center.blended(to: new.center, part), direction: new.direction) } ?? new
        }
        return Self(
            id: id, kind: kind, route: old.route.blended(to: route, part),
            label: label.flatMap { label in frame.map { LaidOutDiagram.Label(latex: label.latex, frame: $0) } }, tilde: sign, cuts: cuts
        )
    }
}

private extension LaidOutDiagram.Face {
    func blended(from old: Self, _ part: CGFloat) -> Self {
        func mix(_ before: [CGPoint], _ after: [CGPoint]) -> [CGPoint] {
            before.count == after.count ? zip(before, after).map { $0.blended(to: $1, part) } : after
        }
        let sign = badge.map { new in
            old.badge.map { Badge(center: $0.center.blended(to: new.center, part), radius: $0.radius + (new.radius - $0.radius) * part) } ?? new
        }
        return Self(
            id: id, ids: ids, outline: mix(old.outline, outline), tile: mix(old.tile, tile), badge: sign
        )
    }
}

/// Curves of motion. All take any number and clamp it to 0 ... 1.
enum DiagramEase {
    static func clamp(_ t: CGFloat) -> CGFloat { max(0, min(1, t)) }

    /// Fast away, long settle.
    static func out(_ t: CGFloat) -> CGFloat { 1 - pow(1 - clamp(t), 4) }

    static func inOut(_ t: CGFloat) -> CGFloat {
        let t = clamp(t)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// Goes a little too far and comes back.
    static func overshoot(_ t: CGFloat) -> CGFloat {
        let u = clamp(t) - 1
        return 1 + 2.4 * u * u * u + 1.4 * u * u
    }

    /// The part of `t` between two moments, as 0 ... 1.
    static func span(_ t: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat { clamp((t - start) / (end - start)) }
}
