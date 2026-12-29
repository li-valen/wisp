import CoreGraphics
import Foundation
import WispHandsCore

/// What is known about the window while a program runs, looked up beside it: where it must not click, and why it has to end. Reading it asks nobody.
public final class ReflexFence: @unchecked Sendable {  // everything mutable is guarded by `lock`
    private let lock = NSLock()
    private var closed: [CGRect] = []
    private var reason: ReflexRefusal?
    /// Such as the slip with the Stop button.
    private let always: [CGRect]

    public init(always: [CGRect] = []) { self.always = always }

    /// The first reason stays.
    var trouble: ReflexRefusal? {
        get { lock.withLock { reason } }
        set { lock.withLock { reason = reason ?? newValue } }
    }

    /// In Quartz points.
    func close(_ places: [CGRect]) { lock.withLock { closed = places } }

    func isClosed(_ place: CGPoint) -> Bool { lock.withLock { closed + always }.contains { $0.contains(place) } }
}

/// Looks after a running program from beside it: whether its window is still there and on top, and what has come up in it. Call `look` again and again.
struct ReflexWatch {
    private static let betweenLists = 0.5, betweenReadings = 2.0, betweenSites = 2.0

    let fence: ReflexFence
    let app: FrontApp?
    /// Why it must not go on, by what macOS says about windows and typing. Costs a millisecond.
    let around: () -> ReflexRefusal?
    /// Costs some ten.
    let list: () -> ElementList?
    /// What stands in the newest picture, if that is a new one. Costs a tenth of a second.
    let words: () -> [String]
    /// Whether the window shows another site than at the beginning. Asks the browser, so only once its title has changed.
    let hasLeft: () -> Bool
    /// Only what lies in there counts.
    let area: CGRect?
    private var listed = -Double.infinity, read: Double, asked = -Double.infinity, title: String?

    init(
        fence: ReflexFence, app: FrontApp?, area: CGRect?, at now: Double, around: @escaping () -> ReflexRefusal?, list: @escaping () -> ElementList?,
        words: @escaping () -> [String], hasLeft: @escaping () -> Bool = { false }
    ) {
        (self.fence, self.app, self.area, self.around, self.list, self.words, self.hasLeft, read) = (fence, app, area, around, list, words, hasLeft, now)
        title = app?.window
    }

    /// False once there is a reason to end.
    mutating func look(at now: Double) -> Bool {
        if let trouble = around() { fence.trouble = trouble }
        if now - listed >= Self.betweenLists, let list = list() {
            listed = now
            fence.trouble = ReflexGuard.refusal(in: list, area: area)
            fence.close(ReflexGuard.outOfBounds(in: list))
            // Some games count in their title all the time.
            if let next = list.app?.window, next != title, now - asked >= Self.betweenSites {
                (title, asked) = (next, now)
                if hasLeft() { fence.trouble = .otherSite }
            }
        }
        if now - read >= Self.betweenReadings {
            read = now
            fence.trouble = ReflexGuard.refusal(in: ElementList(app: app, elements: []), words: words())
        }
        return fence.trouble == nil
    }
}
