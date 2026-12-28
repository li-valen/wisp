import CoreGraphics

/// Finds the control that a mark was meant for, so that it sits right on it. Claude reads a place off a picture and is often some points off.
///
/// A wrong button is worse than a ring that is a little off, so in doubt nothing moves. Plain text is in no list: a ring around a word must
/// not jump to the control beside it.
public struct MarkFit: Equatable, Sendable {
    public static let nothing = MarkFit(controls: [], window: nil)

    /// How far beside a control the middle of a guess may lie.
    private static let reach: CGFloat = 16
    /// How much wider or higher than the control a guess may be. A frame around three small buttons is more.
    private static let air: CGFloat = 32
    /// A smaller guess is about something in the control.
    private static let leastShare: CGFloat = 1 / 3
    /// The part of the smaller one that has to lie on the other, and that part if the middle of the guess is beside the control: the end
    /// of a ring around a short word often lies on the small button after it.
    private static let leastOverlap: CGFloat = 0.25, leastOverlapBeside: CGFloat = 0.5
    /// How much nearer than the next one a control has to be.
    private static let clearLead: CGFloat = 4
    private static let mostOfWindow: CGFloat = 1 / 3
    /// Up to this length a side is that of a button or a row, and a pin goes to its middle.
    private static let buttonSide: CGFloat = 48
    /// A row across the whole window is too wide for a ring around one place on it.
    private static let widestRing: CGFloat = 320
    private static let usualRing = CGSize(width: 44, height: 44)

    private let controls: [CGRect]
    private let fixed: [CGRect]

    /// All of these in the same coordinates, whichever those are.
    /// - Parameters:
    ///   - fixed: Those of them that stay where they are when something is scrolled.
    ///   - window: Where the controls are. Nil when that is not known.
    public init(controls: [CGRect], fixed: [CGRect] = [], window: CGRect?) {
        let most = window.map { $0.width * $0.height * Self.mostOfWindow } ?? .infinity
        self.controls = controls.filter { $0.width > 0 && $0.height > 0 && $0.width * $0.height <= most }
        self.fixed = fixed
    }

    /// The control that this ring or frame is around, or nil when it is none or could be two.
    public func control(for guess: CGRect) -> CGRect? {
        let options = controls.filter { Self.mayMean($0, guess) }.map { (frame: $0, miss: $0.farthestSide(from: guess)) }
        guard let best = options.min(by: { $0.miss < $1.miss }) else { return nil }
        let isDoubtful = options.contains { $0.miss - best.miss < Self.clearLead && $0.frame.farthestSide(from: best.frame) >= Self.clearLead }
        return isDoubtful ? nil : best.frame
    }

    /// Where a pin or the companion points: the middle of a button, and the middle line of a row, if it was put on one.
    public func spot(for guess: CGPoint) -> CGPoint {
        guard let around = smallest(at: guess) else { return guess }
        return CGPoint(
            x: around.width <= Self.buttonSide ? around.midX : guess.x, y: around.height <= Self.buttonSide ? around.midY : guess.y
        )
    }

    /// The ring for a place that was only pointed at: around its button or row, or as large as a button when no list knows one there.
    public func ring(around spot: CGPoint) -> CGRect {
        if let around = smallest(at: spot), around.height <= Self.buttonSide, around.width <= Self.widestRing { return around }
        let size = Self.usualRing
        return CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Whether what is at this place stays there when its window is scrolled, like a button in a toolbar. False when nobody knows. What a large
    /// one holds can scroll in it.
    public func isFixed(at spot: CGPoint) -> Bool {
        smallest(at: spot).map { $0.height <= Self.buttonSide && fixed.contains($0) } ?? false
    }

    private func smallest(at spot: CGPoint) -> CGRect? {
        controls.filter { $0.contains(spot) }.min { $0.width * $0.height < $1.width * $1.height }
    }

    private static func mayMean(_ control: CGRect, _ guess: CGRect) -> Bool {
        let (size, guessed) = (control.width * control.height, guess.width * guess.height)
        let (shared, middle) = (control.intersection(guess), CGPoint(x: guess.midX, y: guess.midY))
        return control.insetBy(dx: -reach, dy: -reach).contains(middle)
            && guess.width <= control.width + air && guess.height <= control.height + air
            && guessed >= size * leastShare
            && !shared.isNull && shared.width * shared.height >= min(size, guessed) * (control.contains(middle) ? leastOverlap : leastOverlapBeside)
    }
}

private extension CGRect {
    /// How far the side that fits worst is off.
    func farthestSide(from other: CGRect) -> CGFloat {
        max(abs(minX - other.minX), abs(maxX - other.maxX), abs(minY - other.minY), abs(maxY - other.maxY))
    }
}
