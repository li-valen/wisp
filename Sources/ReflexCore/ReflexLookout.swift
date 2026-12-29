import CoreGraphics
import WispHandsCore

/// Whether a click or a key may go out, asked right before each of them. The watch beside the program may be busy with the controls just then, and only knows where
/// the last click went. For one program, on its thread.
final class ReflexLookout {
    /// What macOS has said that long ago still counts. So a burst asks once in five clicks, and is a frame behind at most.
    private static let age = 0.016
    /// The same for a place below something that floats. An app is asked there, which takes longer.
    private static let reachedAge = 0.5

    private let scene: ReflexScene, clock: any ReflexClock
    private var seen: (around: ReflexSurroundings, at: Double)?
    private var reached: [(place: CGPoint, at: Double)] = []

    init(_ scene: ReflexScene, _ clock: any ReflexClock) { (self.scene, self.clock) = (scene, clock) }

    /// - Parameter place: Nil for a key.
    func refusal(at place: CGPoint?) -> ReflexRefusal? {
        let around = look()
        if let refusal = around.refusal { return refusal }
        guard let place, around.floats(over: place), !isReached(place) else { return nil }
        return .covered
    }

    /// Before a burst, so that nobody has to be asked between two of its clicks.
    func getReady(for places: [CGPoint]) {
        let around = look()
        reached = []  // what is left of the burst before would grow too old in the middle of this one
        for place in places where around.refusal == nil && around.floats(over: place) { _ = isReached(place) }
    }

    private func look() -> ReflexSurroundings {
        if let seen, clock.now() - seen.at < Self.age { return seen.around }
        let around = scene.around()
        if around.floating != seen?.around.floating { reached = [] }
        seen = (around, clock.now())
        return around
    }

    private func isReached(_ place: CGPoint) -> Bool {
        reached = reached.filter { clock.now() - $0.at < Self.reachedAge }
        if reached.contains(where: { $0.place == place }) { return true }
        guard scene.reaches(place) else { return false }
        reached += [(place, clock.now())]
        return true
    }
}
