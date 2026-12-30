import Foundation
import WispCore

/// What taps of the shortcut do: two open the panel, three begin hands-free, and one ends or silences it.
extension AppState {
    private static let heldUp: Duration = .milliseconds(60)

    /// The keys go down, for whatever that turns out to be.
    func shortcutGoesDown() {
        handsFree.isThirdAwaited = handsFree.panelComes != nil
        handsFree.panelComes?.cancel()
        handsFree.panelComes = nil
        // While it thinks or was just talked over, a tap is about that, and not about the listening.
        handsFree.wasListening = handsFree.isEarOpen && handsFree.breakIn == nil && (phase != .thinking || isActing)
    }

    /// One tap while it listens ends it. One while it talks or thinks silences it, and it listens at once. A task goes on in any case.
    func tapInHandsFree() {
        guard !handsFree.wasListening, !isActing else { return endHandsFree() }
        handsFree.breakIn = nil
        cancel()
        (handsFree.spokeAt, handsFree.silentSince) = (nil, .now)
    }

    /// Two quick taps open the panel, because the icon in the menu bar can be hidden. A third one may still come, and the panel is not to flash up for that.
    func opensPanelSoon() {
        handsFree.panelComes?.cancel()
        // A single modifier is only known to be held after a moment, because it is typed with as well.
        let wait = TapsInARow.wait(lag: shortcuts.shortcut.isLone ? ChordState.loneWait : .zero)
        handsFree.panelComes = Task { [weak self] in
            // Sleeping only fails when there was a third tap, or a hold.
            do {
                let end = ContinuousClock.now + wait
                try await Task.sleep(until: end, clock: .continuous)
                // Everything was held up, the keys as well, and they may have gone down long ago.
                if end + Self.heldUp < .now { try await Task.sleep(for: Self.heldUp) }
            } catch { return }
            guard !Task.isCancelled, let self else { return }
            handsFree.panelComes = nil
            shortcuts.tapIsSpent()  // whoever taps once more now is late, and that begins nothing
            onDoublePress?()
        }
    }
}
