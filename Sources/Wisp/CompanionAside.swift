import CoreGraphics
import WispHandsCore

/// While Wisp works beside somebody who writes, the companion waits in a corner with what it has to say. They have clicked into their text, and the pointer has
/// been there since: whatever hangs beside it would hang over the next lines.
@MainActor
final class CompanionAside {
    private static let betweenLooks: Duration = .milliseconds(300)

    var isActing = false {
        didSet {
            guard isActing != oldValue else { return }
            isEnding = !isActing
            changed()
        }
    }
    /// The task is over, and how it went still stands there, or is about to. It would hang over the next lines just as well, so it is read here.
    private(set) var isEnding = false
    /// Whether a slip says that somebody else uses the Mac.
    var hasTask = false { didSet { if hasTask != oldValue { changed() } } }
    /// Called now and then, because nobody tells when they begin to type.
    var onLook: () -> Void = {}
    /// Whether Wisp still says or shows something.
    var isRead: () -> Bool = { true }
    /// The boards and the panel, which it must not lie on.
    var papers: () -> [CGRect] = { [] }
    private let isWriting: () -> Bool
    /// Settled when it goes aside, so that it does not move about when a board opens or goes.
    private var settled: (screen: CGRect, place: CGPoint)?
    private var looks: Task<Void, Never>?

    init(isWriting: @escaping () -> Bool) { self.isWriting = isWriting }

    var isOn: Bool { isNeeded && isWriting() }

    /// Where it waits. Nil if it is beside the pointer.
    func place(in screen: CGRect) -> CGPoint? {
        guard isOn else {
            if !isWriting() { isEnding = false }
            settled = nil
            return nil
        }
        if let settled, settled.screen == screen { return settled.place }
        let place = CompanionMotion.aside(in: screen, clearOf: papers())
        settled = (screen, place)
        return place
    }

    /// What it needs there, with what hangs beside it. A board that opens keeps off that.
    var room: CGRect? { isOn ? settled.map { CompanionMotion.room(at: $0.place, in: $0.screen) } : nil }
    private var isNeeded: Bool { isActing || hasTask || isEnding }

    /// They have asked for something new. The answer to that is read where the pointer is.
    func newQuestion() {
        guard isEnding, !isActing else { return }
        isEnding = false
        changed()
    }

    /// Once the mouse has moved, the companion is beside it for good.
    private func look() {
        if isEnding, isRead() || !isWriting() { isEnding = false }
        if !isNeeded { return changed() }
        onLook()
    }

    private func changed() {
        guard isNeeded else {
            looks?.cancel()
            looks = nil
            return onLook()
        }
        guard looks == nil else { return }
        looks = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                do { try await Task.sleep(for: Self.betweenLooks) } catch { return }
            }
        }
    }
}

extension CompanionModel {
    /// Whether there is nothing left to hear or to read of what Wisp says.
    var isRead: Bool {
        switch phase {
        case .idle, .failed: bubble == nil && written == nil
        case .listening, .thinking, .speaking: false
        }
    }
}

extension CompanionMotion {
    private static let edge = CGSize(width: 44, height: 120)

    /// The lower right corner, above the Dock. If a board is there, the lower left one, or else right above that board.
    static func aside(in screen: CGRect, clearOf papers: [CGRect] = []) -> CGPoint {
        let right = CGPoint(x: screen.maxX - edge.width, y: screen.minY + edge.height), left = CGPoint(x: screen.minX + edge.width, y: right.y)
        let inTheWay = papers.filter { $0.intersects(room(at: right, in: screen)) }
        let above = CGPoint(x: right.x, y: (inTheWay.map(\.maxY).max() ?? 0) + CompanionMetrics.bubbleHalfHeight + clearance)
        return [right, left, above].first { place in
            let room = room(at: place, in: screen)
            return screen.contains(room) && !papers.contains { $0.intersects(room) }
        } ?? right
    }

    private static let clearance: CGFloat = 8

    /// The ember and the widest slip beside it, towards the middle of the screen.
    static func room(at place: CGPoint, in screen: CGRect) -> CGRect {
        let (ember, slip, half) = (CompanionMetrics.auraRadius, CompanionMetrics.slipReach, CompanionMetrics.bubbleHalfHeight)
        return CGRect(x: place.x > screen.midX ? place.x - slip : place.x - ember, y: place.y - half, width: slip + ember, height: half * 2)
    }
}

extension AppState {
    /// Whether they have typed since they used the mouse last. As soon as it moves, the companion is beside it again.
    var isWritingAtPointer: Bool {
        let person = hands.plainTools.person
        return person.sinceTyping() < person.mouseQuiet()
    }
}
