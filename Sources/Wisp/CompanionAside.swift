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
    private let isWriting: () -> Bool
    private var looks: Task<Void, Never>?

    init(isWriting: @escaping () -> Bool) { self.isWriting = isWriting }

    var isOn: Bool { isNeeded && isWriting() }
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

    /// The lower right corner, above the Dock.
    static func aside(in screen: CGRect) -> CGPoint { CGPoint(x: screen.maxX - edge.width, y: screen.minY + edge.height) }
}

extension AppState {
    /// Whether they have typed since they used the mouse last. As soon as it moves, the companion is beside it again.
    var isWritingAtPointer: Bool {
        let person = hands.plainTools.person
        return person.sinceTyping() < person.mouseQuiet()
    }
}
