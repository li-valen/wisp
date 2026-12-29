import CoreGraphics
import Foundation
import WispCanvas
import WispCore

/// Where the companion is sent, and how it comes back.
extension Overlay {
    /// In points. A flight this short is not worth waiting for.
    private static let nearby = 6.0

    /// Sends the companion to a point on the desktop, in AppKit global coordinates, where it shows `label`.
    /// A point that is on no screen is moved to the edge of the closest one.
    /// - Parameters:
    ///   - tint: What can be seen on the screen there.
    ///   - isRinged: Whether the very place gets a small ring.
    ///   - limit: The longest the flight may take, in seconds, when something waits for it.
    /// - Returns: How long it takes. 0 when nothing can be seen flying: the companion is hidden, is there already, or only fades.
    @discardableResult
    func fly(to target: CGPoint, label: String, tint: MarkTint = .coral, isRinged: Bool = true, within limit: Double = .infinity) -> Double {
        homeward?.cancel()
        guard isShown, target.x.isFinite, target.y.isFinite, let screen = screenFrame(near: target) else { return 0 }
        if !isReading { clearBubble() }
        var perch = Perch(target: screen.nearestPoint(to: target), label: label, screen: screen)
        (perch.spot, perch.tint) = (isRinged ? screen.nearestPoint(to: target) : nil, tint)
        let way = hypot(perch.center.x - motion.position.x, perch.center.y - motion.position.y)
        let flight = FlightPath(from: motion.position, to: perch.center, within: limit)
        motion = motion.departing(for: perch, within: limit)
        wake()
        return model.isMotionReduced || way <= Self.nearby ? 0 : flight.duration
    }

    /// Flies to a mark, draws it and stays beside it. Returns how long it takes until the pen begins, in seconds.
    func draw(_ job: PenJob) -> Double {
        homeward?.cancel()
        guard isShown else { return 0 }
        if !isReading { clearBubble() }
        let next = motion.departing(toDraw: job, isMotionReduced: model.isMotionReduced)
        motion = next.motion
        write(slip)
        wake()
        return next.wait
    }

    /// The voice is ahead: what it draws now has to be done in so many seconds.
    func hurry(within limit: Double) { motion = motion.hurrying(within: limit) }

    /// The way there, and long enough to see where it is.
    private static let visitLength: Duration = .seconds(4)

    /// The same for a place that no answer is about: the companion comes back by itself, unless it is sent elsewhere before.
    func visit(_ target: CGPoint, label: String) {
        fly(to: target, label: label, isRinged: false)
        homeward = Task { [weak self] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: Self.visitLength) } catch { return }
            if !Task.isCancelled { self?.returnHome() }
        }
    }

    /// Brings the companion back to the pointer and clears its label. A message that is still being read comes along. Does nothing more when it is already there.
    func returnHome() {
        homeward?.cancel()
        let isBeingRead = note?.stays == false && noteTimeout != nil
        if !isBeingRead { clearBubble() }
        motion = motion.headingHome()
        // Wisp still waits for them.
        if isShown, let left = note?.afterReading { setBubble(left) }
        write(slip)
        wake()
    }
}
