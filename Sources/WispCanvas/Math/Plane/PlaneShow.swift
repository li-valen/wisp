import Foundation

/// One plane over time: when it came, when it starts to move, and what it takes the place of. Immutable.
///
/// Nothing jumps. Whatever is new fades in over what was there, and only then does the plane move.
struct PlaneShow: @unchecked Sendable {
    static let fade: TimeInterval = CanvasTheme.arrival
    /// The plane with nothing done to it is there for a moment before it moves.
    static let pause: TimeInterval = 0.12

    let plane: LaidOutPlane
    let ink: PlaneInk
    /// Counts changes, to tell one from the next.
    let version: Int
    /// What does not move, under what does.
    let background: InkPicture?
    /// What was there before, under what fades in.
    let old: InkPicture?
    private let since: Date
    /// Nil when it is not to move at all.
    private let start: Date?

    /// `resting` is the picture that is on the paper now, or nil while something moves.
    init(
        _ plane: LaidOutPlane, _ theme: CanvasTheme, after last: PlaneShow?, resting: InkPicture?, displayScale: CGFloat, isStill: Bool, at now: Date
    ) {
        self.plane = plane
        ink = PlaneInk(plane, theme)
        background = ink.background(displayScale: displayScale)
        version = (last?.version ?? 0) + 1
        let isNew = last.map { $0.plane.matrix != plane.matrix || $0.plane.plane != plane.plane || plane.plays > $0.plane.plays } ?? true
        // A vector or a highlight that comes while the plane moves joins in. After that, it fades in like anything new.
        let joined = last.flatMap { !isNew && now < $0.end ? $0 : nil }
        start = isStill ? nil : isNew ? now.addingTimeInterval(Self.fade + Self.pause) : last?.start
        since = joined?.since ?? now
        old = joined.map(\.old) ?? last.flatMap { last in resting ?? last.ink.picture(at: last.moment(at: now), displayScale: displayScale) }
    }

    /// When nothing moves any more.
    var end: Date { max(since.addingTimeInterval(Self.fade), start?.addingTimeInterval(PlaneMotion.duration) ?? .distantPast) }

    /// How far the plane is, from 0 to 1 at an even pace.
    func moment(at now: Date) -> Double {
        guard let start else { return 1 }
        return max(0, min(1, now.timeIntervalSince(start) / PlaneMotion.duration))
    }

    /// How much there is of the new drawing and of the old one under it. The old one only goes when the new one is all there,
    /// so what they share never gets paler.
    func arrival(at now: Date) -> (new: Double, old: Double) {
        let part = max(0, min(1, now.timeIntervalSince(since) / Self.fade))
        return (min(1, part / 0.7), max(0, min(1, (1 - part) / 0.3)))
    }
}
