import AppKit
import SwiftUI

/// One click-through window for the marks of an answer on a screen, and one for each set of marks that is kept there. A window never gets
/// other marks than its own, so nothing that is drawn is drawn anew.
@MainActor
final class MarkWindows {
    private var panels: [UUID: (frame: CGRect, panel: NSPanel)] = [:]

    /// All that is marked, each once: for a moment, marks that are being kept are in both. What is hidden waits for its window.
    static func layers(_ screens: [DrawnScreen], kept: [KeptMarks], hidden: Set<UUID> = []) -> [(screen: DrawnScreen, isInSight: Bool)] {
        let staying = Set(kept.map(\.screen.layer))
        return kept.map { ($0.screen, $0.isInSight) } + screens.filter { $0.hasMarks && !staying.contains($0.layer) }.map { ($0, !hidden.contains($0.layer)) }
    }

    func show(_ screens: [DrawnScreen], kept: [KeptMarks], hidden: Set<UUID>) {
        let drawn = Self.layers(screens, kept: kept, hidden: hidden)
        for (layer, window) in panels where !drawn.contains(where: { $0.screen.layer == layer && $0.screen.displayFrame == window.frame }) {
            window.panel.close()
            panels[layer] = nil
        }
        for (screen, isInSight) in drawn {
            let panel = panel(for: screen)
            if isInSight, !panel.isVisible { panel.orderFrontRegardless() }
            if !isInSight { panel.orderOut(nil) }
        }
    }

    private func panel(for screen: DrawnScreen) -> NSPanel {
        if let known = panels[screen.layer]?.panel {
            if let host = known.contentView as? NSHostingView<MarksLayer>, host.rootView.screen != screen { host.rootView = MarksLayer(screen: screen) }
            return known
        }
        let host = NSHostingView(rootView: MarksLayer(screen: screen))
        host.sizingOptions = []
        // Without this the menu bar and the notch would push every mark away from its spot.
        host.safeAreaRegions = []
        let panel = NSPanel.clear(frame: screen.displayFrame, level: .marks, isClickThrough: true)
        panel.contentView = host
        panel.setFrame(screen.displayFrame, display: false)
        panels[screen.layer] = (screen.displayFrame, panel)
        return panel
    }
}
