import CoreGraphics

extension RiskWindow {
    /// The ember sits beside the button, with its label.
    private static let emberRoom: CGFloat = 64
    private static let pointerRoom: CGFloat = 24

    /// Away from the pointer, and if there is room not over the button either: the ember has just flown there to show what it is about.
    static func origin(for size: CGSize, in area: CGRect, awayFrom pointer: CGPoint, and button: CGPoint?) -> CGPoint {
        let usual = origin(for: size, in: area, awayFrom: pointer)
        let isAway = { (origin: CGPoint, spot: CGPoint, room: CGFloat) in
            !CGRect(origin: origin, size: size).insetBy(dx: 1 - room, dy: 1 - room).contains(spot)
        }
        guard let button, !isAway(usual, button, emberRoom) else { return usual }
        let spots = [(button, emberRoom), (pointer, pointerRoom)]
        let across = [usual.x] + spots.flatMap { [$0.x + $1, $0.x - $1 - size.width] }
        let up = [usual.y] + spots.flatMap { [$0.y + $1, $0.y - $1 - size.height] }
        let way = { (origin: CGPoint) in abs(origin.x - usual.x) + abs(origin.y - usual.y) }
        let free = across.flatMap { x in up.map { CGPoint(x: x.rounded(), y: $0.rounded()) } }.filter { origin in
            area.contains(CGRect(origin: origin, size: size)) && spots.allSatisfy { isAway(origin, $0, $1) }
        }
        return free.min { way($0) < way($1) } ?? usual
    }
}
