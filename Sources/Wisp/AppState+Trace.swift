import Combine
import CoreGraphics
import WispCore

/// "What is this?" with the pointer around it. `PointerTrail` notices the loop, `Traced` knows what is inside it, and `CloseUp`
/// takes a sharp picture of it. Without a mark none of this changes what is sent.
extension AppState {
    /// It reads the same pointer as the camera, so tests that replace that one never follow the real one. The marks go as soon
    /// as the answer is spoken, over or given up.
    func makeTrail(following pointer: @escaping () -> CGPoint) -> PointerTrail {
        let trail = PointerTrail(pointer: pointer)
        trail.fades = $phase.sink { [weak trail] phase in
            if phase != .listening, phase != .thinking { trail?.fade() }
        }
        return trail
    }

    /// Finds out what was marked and takes the close-ups, at the same time as the pictures.
    func lookCloser(at marks: [PointerMark], found displays: Task<[Shot], Error>?) async -> Traced {
        var traced = Traced(marks, on: drawings.boards)
        guard !traced.places.isEmpty else { return traced }
        do {
            traced.closeUps = await CloseUp.pictures(of: traced.places, from: try await camera.usableShots(from: displays))
        } catch {
            return traced  // the pictures of the screens fail in the same way, and that is reported
        }
        return traced
    }
}
