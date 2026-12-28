import CoreGraphics

/// The companion on the screens, as the rest of Wisp uses it: `Overlay`, or in a test one that only notes what it is told.
@MainActor
protocol Companion: AnyObject {
    func show()
    func hide()
    /// - Returns: How long it takes, in seconds. 0 when nothing can be seen flying.
    @discardableResult
    func fly(to target: CGPoint, label: String, within limit: Double) -> Double
    func visit(_ target: CGPoint, label: String)
    func returnHome()
}

extension Overlay: Companion {}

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
