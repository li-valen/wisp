import Foundation

/// One plane over time: when it came, when it starts to move, and what it takes the place of. Immutable.
///
/// Nothing jumps. Whatever is new fades in over what was there, and only then does the plane move. With Reduce Motion it never
/// moves. Asked to play it again, it then shows the start as a still picture, and after a moment the end.
struct PlaneShow: @unchecked Sendable {
    static let fade: TimeInterval = CanvasTheme.arrival
    /// The plane with nothing done to it is there for a moment before it moves.
    static let pause: TimeInterval = 0.12
    /// How long the start stays when nothing may move.
    static let glance: TimeInterval = 1.2

    private enum Way: Equatable {
        /// The end is there from the start.
        case still
        case moving(from: Date)
        /// The end, then the start, then the end again.
        case glancing
    }

    let plane: LaidOutPlane
    let ink: PlaneInk
    /// Counts changes, to tell one from the next.
    let version: Int
    /// What does not move, under what does.
    let background: InkPicture?
    /// What was there before, under what fades in.
    let old: InkPicture?
    private let since: Date
    private let way: Way

    /// `resting` is the picture that is on the paper now, or nil while something moves. Without a `last` one it is the finished plane that was there first.
    init(_ plane: LaidOutPlane, after last: PlaneShow?, resting: InkPicture?, displayScale: CGFloat, isStill: Bool, at now: Date) {
        self.plane = plane
        ink = PlaneInk(plane, .light)
        background = ink.background(displayScale: displayScale)
        version = (last?.version ?? 0) + 1
        let isNew = last.map { $0.plane.matrix != plane.matrix || $0.plane.plane != plane.plane } ?? true
        let isAsked = last.map { plane.plays > $0.plane.plays } ?? false
        // A vector is there to be carried along, so a new one starts the plane again. A highlight only fades in.
        let hasNewVector = plane.board.plane.vectors.contains { last?.plane.board.plane.vectors.contains($0) == false }
        // What comes before the last change is done joins in, unless it takes a motion that is not under way.
        let joined = last.flatMap { last in
            let isEnough = last.way == .glancing || !isAsked && (last.way != .still || isStill || !hasNewVector)
            return now < last.end && !isNew && isEnough ? last : nil
        }
        if let joined {
            way = joined.way
        } else if isStill {
            way = isAsked && !isNew ? .glancing : .still
        } else {
            way = isNew || isAsked || hasNewVector ? .moving(from: now.addingTimeInterval(Self.fade + Self.pause)) : .still
        }
        since = joined?.since ?? now
        old = joined.map(\.old) ?? last.map { last in resting ?? last.ink.picture(at: last.moment(at: now), displayScale: displayScale) } ?? resting
    }

    /// When nothing changes any more.
    var end: Date {
        switch way {
        case .still: since.addingTimeInterval(Self.fade)
        case let .moving(start): start.addingTimeInterval(PlaneMotion.duration)
        case .glancing: since.addingTimeInterval(Self.fade * 2 + Self.glance)
        }
    }

    /// How far the plane is, from 0 to 1 at an even pace.
    func moment(at now: Date) -> Double {
        switch way {
        case .still: 1
        case let .moving(start): max(0, min(1, now.timeIntervalSince(start) / PlaneMotion.duration))
        case .glancing: now < end ? 0 : 1
        }
    }

    /// How much there is of the new drawing and of the old one under it. The old one only goes when the new one is all there,
    /// so what they share never gets paler.
    func arrival(at now: Date) -> (new: Double, old: Double) {
        let isLeaving = way == .glancing && now >= end.addingTimeInterval(-Self.fade) && now < end
        let time = isLeaving ? end.timeIntervalSince(now) : now.timeIntervalSince(since)
        let part = max(0, min(1, time / Self.fade))
        return (min(1, part / 0.7), max(0, min(1, (1 - part) / 0.3)))
    }
}
