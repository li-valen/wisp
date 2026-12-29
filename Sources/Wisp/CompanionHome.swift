import CoreGraphics

extension CompanionMotion {
    /// From the middle of the companion to the edge of something circled: the dabs that go around it, and a little air.
    private static let clearance: CGFloat = 30
    /// The lines above and below belong to what was circled, such as the step before. So a place beside it may be this much farther.
    private static let detour: CGFloat = 40

    /// The companion's place next to the pointer, but off everything that was circled. A loop ends where it began, so the usual
    /// place is inside it, on top of the very thing that the person asks about. Then it is the nearest free place outside.
    /// - Parameter slip: How much room a written slip needs on that side of what the companion keeps off, if there is any.
    static func home(beside pointer: CGPoint, in screen: CGRect, clearOf circled: [CGRect], leavingRoomFor slip: CGSize = .zero) -> CGPoint {
        let usual = home(beside: pointer, in: screen)
        let taken = circled.map { $0.insetBy(dx: -clearance, dy: -clearance) }
        func isFree(_ place: CGPoint) -> Bool {
            !taken.contains { $0.minX < place.x && place.x < $0.maxX && $0.minY < place.y && place.y < $0.maxY }
        }
        guard !isFree(usual) else { return usual }
        func way(to place: CGPoint, _ extra: CGFloat = 0, slip: CGVector) -> (place: CGPoint, length: CGFloat, hasRoom: Bool) {
            let end = CGPoint(x: place.x + slip.dx, y: place.y + slip.dy)
            return (place, hypot(place.x - pointer.x, place.y - pointer.y) + extra, screen.contains(end))
        }
        let room = screen.insetBy(dx: clearance, dy: clearance)
        // With no room anywhere, such as in a loop around the whole screen, it stays by the pointer.
        let ways = taken.flatMap { area in
            [way(to: CGPoint(x: area.maxX.rounded(.up), y: usual.y), slip: CGVector(dx: slip.width, dy: 0)),
             way(to: CGPoint(x: area.minX.rounded(.down), y: usual.y), slip: CGVector(dx: -slip.width, dy: 0)),
             way(to: CGPoint(x: usual.x, y: area.minY.rounded(.down)), detour, slip: CGVector(dx: 0, dy: -slip.height)),
             way(to: CGPoint(x: usual.x, y: area.maxY.rounded(.up)), detour, slip: CGVector(dx: 0, dy: slip.height))]
        }.filter { room.contains($0.place) && isFree($0.place) }
        return (ways.filter(\.hasRoom).min { $0.length < $1.length } ?? ways.min { $0.length < $1.length })?.place ?? usual
    }
}

extension CGPoint {
    func gap(to other: CGPoint) -> Double { hypot(other.x - x, other.y - y) }
}

extension CGRect {
    func nearestPoint(to point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
    }

    /// From a place to a screen.
    func distance(to point: CGPoint) -> Double {
        if contains(point) { return 0 }
        let nearest = nearestPoint(to: point)
        // On a far edge the distance is 0 as well, but the screen that really contains the point has to win.
        return max(hypot(point.x - nearest.x, point.y - nearest.y), .leastNonzeroMagnitude)
    }
}
