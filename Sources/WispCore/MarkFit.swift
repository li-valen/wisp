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
    /// The part of the smaller one that has to lie on the other.
    private static let leastOverlap: CGFloat = 0.25
    /// How much nearer than the next one a control has to be.
    private static let clearLead: CGFloat = 4
    private static let mostOfWindow: CGFloat = 1 / 3
    /// Up to this length a side is that of a button or a row, and a pin goes to its middle.
    private static let buttonSide: CGFloat = 48

    private let controls: [CGRect]

    /// All of these in the same coordinates, whichever those are.
    /// - Parameter window: Where the controls are. Nil when that is not known.
    public init(controls: [CGRect], window: CGRect?) {
        let most = window.map { $0.width * $0.height * Self.mostOfWindow } ?? .infinity
        self.controls = controls.filter { $0.width > 0 && $0.height > 0 && $0.width * $0.height <= most }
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
        let around = controls.filter { $0.contains(guess) }.min { $0.width * $0.height < $1.width * $1.height }
        guard let around else { return guess }
        return CGPoint(
            x: around.width <= Self.buttonSide ? around.midX : guess.x, y: around.height <= Self.buttonSide ? around.midY : guess.y
        )
    }

    private static func mayMean(_ control: CGRect, _ guess: CGRect) -> Bool {
        let (size, guessed) = (control.width * control.height, guess.width * guess.height)
        let shared = control.intersection(guess)
        return control.insetBy(dx: -reach, dy: -reach).contains(CGPoint(x: guess.midX, y: guess.midY))
            && guess.width <= control.width + air && guess.height <= control.height + air
            && guessed >= size * leastShare
            && !shared.isNull && shared.width * shared.height >= min(size, guessed) * leastOverlap
    }
}

private extension CGRect {
    /// How far the side that fits worst is off.
    func farthestSide(from other: CGRect) -> CGFloat {
        max(abs(minX - other.minX), abs(maxX - other.maxX), abs(minY - other.minY), abs(maxY - other.maxY))
    }
}
