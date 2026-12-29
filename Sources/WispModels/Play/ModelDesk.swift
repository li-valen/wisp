import AppKit

/// What one model does under a hand: it turns, a part of it is lit, and its name comes up.
@MainActor
public final class ModelDesk: ObservableObject {
    /// The part that was clicked, with its name and the place of the line to it.
    public struct Lit: Equatable {
        public let id: String, name: String
        public internal(set) var spot: CGPoint
        public let place: CGPoint
        /// The same spot on the part itself.
        let anchor: Place
    }

    public let model: Model
    @Published public private(set) var lit: Lit?
    /// Called with a part that was clicked, so that somebody says more about it.
    public var onPart: ((ModelPart) -> Void)?
    /// The view has to draw again, and goes on for as long as `isMoving`.
    var onChange: () -> Void = {}
    var size = CGSize.zero
    private(set) var turning: Turning
    private let now: () -> TimeInterval
    private var pressedAt: CGPoint?

    /// A hand is never quite still during a click.
    private static let clickRoom: CGFloat = 3

    public init(_ model: Model, reducesMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, now: @escaping () -> TimeInterval = { CACurrentMediaTime() }) {
        (self.model, self.now) = (model, now)
        turning = Turning(model.view, at: now(), isStill: reducesMotion)
    }

    public var view: Viewpoint { turning.view(at: now()) }
    public var pose: ModelPose { turning.pose(at: now()) }
    var isMoving: Bool { turning.isMoving(at: now()) }

    // MARK: - The hand. Places are in points from the top left corner.

    public func press(at point: CGPoint) {
        pressedAt = point
        turning = turning.grabbed(at: point, now())
        onChange()
    }

    public func drag(to point: CGPoint) {
        if let start = pressedAt, hypot(point.x - start.x, point.y - start.y) < Self.clickRoom { return }
        pressedAt = nil
        turning = turning.dragged(to: point)
        moved()
    }

    /// - Parameter clicks: 2 for a double click, which brings the model back to where it stood.
    public func release(clicks: Int = 1) {
        turning = turning.letGo()
        guard let point = pressedAt else { return settle() }
        pressedAt = nil
        if clicks > 1 { return putBack() }
        light(model.part(at: point, from: view, pose: pose, size: size))
    }

    /// After a turn the name may lie on the model, or its part may be behind. Then the name moves, and otherwise it stays.
    func settle() {
        guard let lit, let part = model.parts.first(where: { $0.id == lit.id }) else { return }
        let map = PartMap(model, from: view, pose: pose, size: size, meant: lit.id), box = ModelName.frame(of: lit.name, at: lit.place)
        let isFree = [box.minX, box.midX, box.maxX].allSatisfy { map.part(at: CGPoint(x: $0, y: box.midY)) == nil }
        if !isFree || map.part(at: lit.spot)?.id != lit.id { self.lit = named(part) }
        onChange()
    }

    public func putBack() {
        turning = turning.returned(at: now())
        moved()
    }

    /// Lights a part, for a click or because the voice is about it. Nil puts the light out.
    public func light(_ part: ModelPart?) {
        lit = part.flatMap(named)
        onChange()
        if let part, lit != nil { onPart?(part) }
    }

    private func named(_ part: ModelPart) -> Lit? {
        guard !part.name.isEmpty, size.width > 0, size.height > 0 else { return nil }
        let map = PartMap(model, from: view, pose: pose, size: size, meant: part.id)
        guard let anchor = map.spot(on: part.id) else { return nil }
        let spot = model.point(of: anchor, on: part.id, from: view, pose: pose, size: size)
        return Lit(id: part.id, name: part.name, spot: spot, place: ModelName.place(for: part.name, spot: spot, in: size) { map.part(at: $0) == nil }, anchor: anchor)
    }

    public func pose(_ pose: ModelPose) {
        turning = turning.posed(pose, at: now())
        moved()
    }

    /// The line to a name goes along with its part.
    func moved() {
        if let lit { self.lit?.spot = model.point(of: lit.anchor, on: lit.id, from: view, pose: pose, size: size) }
        onChange()
    }
}
