import CoreGraphics
import WispHandsCore

/// While Wisp works beside somebody who writes, the companion waits in a corner with what it has to say. They have clicked into their text, and the pointer has
/// been there since: whatever hangs beside it would hang over the next lines.
@MainActor
final class CompanionAside {
    private static let betweenLooks: Duration = .milliseconds(300)

    var isActing = false { didSet { if isActing != oldValue { changed() } } }
    /// Whether a slip says that somebody else uses the Mac.
    var hasTask = false { didSet { if hasTask != oldValue { changed() } } }
    /// Called now and then, because nobody tells when they begin to type.
    var onLook: () -> Void = {}
    private let isWriting: () -> Bool
    private var looks: Task<Void, Never>?

    init(isWriting: @escaping () -> Bool) { self.isWriting = isWriting }

    var isOn: Bool { (isActing || hasTask) && isWriting() }

    private func changed() {
        guard isActing || hasTask else {
            looks?.cancel()
            looks = nil
            return onLook()
        }
        guard looks == nil else { return }
        looks = Task { [weak self] in
            while !Task.isCancelled {
                self?.onLook()
                do { try await Task.sleep(for: Self.betweenLooks) } catch { return }
            }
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
