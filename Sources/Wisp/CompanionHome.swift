import CoreGraphics

extension CompanionMotion {
    /// From the middle of the companion to the edge of something circled: the dabs that go around it, and a little air.
    private static let clearance: CGFloat = 30
    /// The lines above and below belong to what was circled, such as the step before. So a place beside it may be this much farther.
    private static let detour: CGFloat = 40

    /// The companion's place next to the pointer, but off everything that was circled. A loop ends where it began, so the usual
    /// place is inside it, on top of the very thing that the person asks about. Then it is the nearest free place outside.
    static func home(beside pointer: CGPoint, in screen: CGRect, clearOf circled: [CGRect]) -> CGPoint {
        let usual = home(beside: pointer, in: screen)
        let taken = circled.map { $0.insetBy(dx: -clearance, dy: -clearance) }
        func isFree(_ place: CGPoint) -> Bool {
            !taken.contains { $0.minX < place.x && place.x < $0.maxX && $0.minY < place.y && place.y < $0.maxY }
        }
        guard !isFree(usual) else { return usual }
        func way(to place: CGPoint, _ extra: CGFloat = 0) -> (place: CGPoint, length: CGFloat) {
            (place, hypot(place.x - pointer.x, place.y - pointer.y) + extra)
        }
        let room = screen.insetBy(dx: clearance, dy: clearance)
        // With no room anywhere, such as in a loop around the whole screen, it stays by the pointer.
        return taken.flatMap { area in
            [way(to: CGPoint(x: area.maxX.rounded(.up), y: usual.y)), way(to: CGPoint(x: area.minX.rounded(.down), y: usual.y)),
             way(to: CGPoint(x: usual.x, y: area.minY.rounded(.down)), detour), way(to: CGPoint(x: usual.x, y: area.maxY.rounded(.up)), detour)]
        }.filter { room.contains($0.place) && isFree($0.place) }.min { $0.length < $1.length }?.place ?? usual
    }
}
