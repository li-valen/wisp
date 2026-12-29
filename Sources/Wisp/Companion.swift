import CoreGraphics
import WispCanvas

/// The companion as far as marks need it while they are drawn.
@MainActor
protocol PenCompanion: AnyObject {
    func hurry(within limit: Double)
    func returnHome()
}

/// The companion on the screens, as the rest of Wisp uses it: `Overlay`, or in a test one that only notes what it is told.
@MainActor
protocol Companion: PenCompanion {
    func show()
    func hide()
    /// - Returns: How long it takes, in seconds. 0 when nothing can be seen flying.
    @discardableResult
    func fly(to target: CGPoint, label: String, tint: MarkTint, within limit: Double) -> Double
    func visit(_ target: CGPoint, label: String)
    /// Flies to a mark, draws it and stays beside it.
    /// - Returns: How long it takes until the pen begins, in seconds. 0 when nothing can be seen flying.
    func draw(_ job: PenJob) -> Double
    /// Flies ahead to where the pen begins, or to a place, before it is certain where exactly that is.
    func setOut(for job: PenJob)
    func setOut(to target: CGPoint, within limit: Double)
}

extension Companion {
    // Without a way to fly ahead it comes a little later.
    func setOut(for job: PenJob) {}
    func setOut(to target: CGPoint, within limit: Double) {}
    @discardableResult
    func fly(to target: CGPoint, label: String, within limit: Double) -> Double { fly(to: target, label: label, tint: .coral, within: limit) }
}

extension Overlay: Companion {
    func fly(to target: CGPoint, label: String, tint: MarkTint, within limit: Double) -> Double {
        fly(to: target, label: label, tint: tint, isRinged: true, within: limit)
    }
}

/// What the companion is shown in on one screen.
@MainActor
protocol CompanionStage: AnyObject {
    var frame: CGRect { get }
    func show()
    func close()
    /// Centers the companion on a global point, or takes it out of a window it does not reach, which also ends its
    /// animations there. While it crosses from one screen to the next, both show their part of it.
    func place(at center: CGPoint, opacity: Double)
}
