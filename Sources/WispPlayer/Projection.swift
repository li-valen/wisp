import Foundation

/// Where a play is seen. A test has one of its own.
@MainActor
protocol PlayerScreen: AnyObject {
    /// Whether it is in a window yet.
    var isSeen: Bool { get }
    /// Pixels for a point.
    var displayScale: CGFloat { get }
    func show(_ plates: Plates)
    func show(_ print: Print)
    /// The still picture is seen again.
    func clear()
}
