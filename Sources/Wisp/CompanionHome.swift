import CoreGraphics

extension CompanionMotion {
    /// From the middle of the companion to the edge of something circled: the dabs that go around it, and a little air.
    private static let clearance: CGFloat = 30

    /// The companion's place next to the pointer, but off everything that was circled. A loop ends where it began, so the usual
    /// place is inside it, on top of the very thing that the person asks about. Then it is the nearest free place outside.
    static func home(beside pointer: CGPoint, in screen: CGRect, clearOf circled: [CGRect]) -> CGPoint {
        let usual = home(beside: pointer, in: screen)
        let taken = circled.map { $0.insetBy(dx: -clearance, dy: -clearance) }
        func isFree(_ place: CGPoint) -> Bool {
            !taken.contains { $0.minX < place.x && place.x < $0.maxX && $0.minY < place.y && place.y < $0.maxY }
        }
        guard !isFree(usual) else { return usual }
        let room = screen.insetBy(dx: clearance, dy: clearance)
        let beside = taken.flatMap { area in
            [CGPoint(x: area.maxX.rounded(.up), y: usual.y), CGPoint(x: area.minX.rounded(.down), y: usual.y),
             CGPoint(x: usual.x, y: area.minY.rounded(.down)), CGPoint(x: usual.x, y: area.maxY.rounded(.up))]
        }
        func distance(_ place: CGPoint) -> CGFloat { hypot(place.x - pointer.x, place.y - pointer.y) }
        // With no room anywhere, such as in a loop around the whole screen, it stays by the pointer.
        return beside.filter { room.contains($0) && isFree($0) }.min { distance($0) < distance($1) } ?? usual
    }
}
