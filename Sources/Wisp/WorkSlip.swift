import AppKit
import Combine
import SwiftUI
import WispCanvas

/// What stands on the paper under the menu bar: a line of words, and up to three buttons.
struct WorkSlip: Equatable {
    struct Button: Equatable {
        /// What it says, and what VoiceOver says for a sign.
        let name: String
        /// Drawn instead of the name.
        var sign: InkGlyph?
        let press: @MainActor () -> Void

        /// What it does cannot be compared.
        static func == (one: Button, other: Button) -> Bool { one.name == other.name && one.sign == other.sign }
    }

    static let mostButtons = 3

    let words: String
    let buttons: [Button]

    init(_ words: String, buttons: [Button] = []) { (self.words, self.buttons) = (words, Array(buttons.prefix(Self.mostButtons))) }
}

/// The slips that somebody has something to say on. Only one can be seen: the first in the order of `Owner` that has one. The others come back once it is gone.
@MainActor
final class WorkSlips: ObservableObject {
    /// Whose it is, the most important first.
    enum Owner: Int, CaseIterable {
        case task, guide
    }

    /// The one that can be seen.
    @Published private(set) var shown: WorkSlip?
    private var slips: [Owner: WorkSlip] = [:]

    subscript(_ owner: Owner) -> WorkSlip? { slips[owner] }

    /// Hands in what this one has to say now, in the place of what it said before. Nil takes it away.
    func show(_ slip: WorkSlip?, for owner: Owner) {
        slips = slips.filter { $0.key != owner }.merging(slip.map { [owner: $0] } ?? [:]) { _, new in new }
        // Also when it looks the same: its buttons may do something else by now.
        shown = Owner.allCases.lazy.compactMap { self.slips[$0] }.first
    }
}

// MARK: - The paper

/// The same paper and ink as "Do it for me". Always as large as this, whatever stands on it, so a new line never changes its shape.
struct WorkSlipView: View {
    /// Of its window, with room for the rim and the shadow.
    static let size = CGSize(width: 330, height: 44)

    let slip: WorkSlip

    static let paper = TornPaper(size: size, seed: "work")
    private static let ember = EmberDrawing(size: CGSize(width: 11, height: 14.5), weight: 1.3)
    private static let margin: CGFloat = 13

    var body: some View {
        ZStack {
            TornPaperView(paper: Self.paper)
            Self.paper.line.fill(Theme.plum)
            HStack(spacing: 8) {
                EmberArt(drawing: Self.ember)
                Text(verbatim: slip.words)
                    .font(Theme.labelFont)
                    .foregroundStyle(Theme.plum)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(slip.buttons.enumerated()), id: \.offset) { WorkSlipButton(button: $1) }
            }
            .padding(.leading, Self.margin)
            .padding(.trailing, Self.margin - WorkSlipButton.air)
            .offset(y: -2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

private struct WorkSlipButton: View {
    /// Around its words. That belongs to it, too.
    static let air: CGFloat = 5

    let button: WorkSlip.Button
    @State private var isHovered = false

    var body: some View {
        Button(action: button.press) {
            face
                .padding(.horizontal, Self.air)
                .frame(minWidth: 24, minHeight: 26)
                .background { RoundedRectangle(cornerRadius: 6).fill(Theme.apricot.opacity(isHovered ? 0.55 : 0)) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isHovered = $0 }
        .accessibilityLabel(button.name)
    }

    @ViewBuilder private var face: some View {
        if let sign = button.sign {
            InkGlyphView(glyph: sign, side: 15)
        } else {
            Text(verbatim: button.name)
                .font(Theme.labelFont)
                .foregroundStyle(Theme.plum)
                .overlay(alignment: .bottom) { InkSwash().fill(Theme.coral).frame(height: 4).offset(y: 3) }
        }
    }
}

// MARK: - Its window

/// Hangs the slip under the menu bar of the display with the pointer. There it stays until it is gone, whatever it says meanwhile. The keyboard stays with the
/// app in front.
@MainActor
final class WorkSlipWindow {
    private static let arrival: TimeInterval = 0.18
    /// Nobody clicks something on purpose that has only just come. Until then a click goes to what is under it.
    private static let calm: Duration = .milliseconds(400)
    private static let gap: CGFloat = 4

    private let drawings: Drawings
    private let place: WindowPlace
    private var panel: NSPanel?
    private var host: FirstClickHost<WorkSlipView>?
    private var names: [String] = []
    private var isCalm = false { didSet { letThrough() } }
    private var calming: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(_ drawings: Drawings) {
        self.drawings = drawings
        place = WindowPlace(.work, in: drawings)
        // @Published announces a value before storing it, so only the value passed in is current.
        drawings.workSlips.$shown.sink { [weak self] in self?.show($0) }.store(in: &subscriptions)
        drawings.$isLending.removeDuplicates().sink { [weak self] in self?.letThrough(isLending: $0) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.hangAnew() }.store(in: &subscriptions)
    }

    /// In the middle, right under the menu bar.
    static func frame(on displays: [Display], pointer: CGPoint) -> CGRect? {
        guard let display = displays.first(where: { $0.holds(pointer) }) ?? displays.first else { return nil }
        let (size, room) = (WorkSlipView.size, display.visibleFrame)
        return CGRect(x: (room.midX - size.width / 2).rounded(), y: room.maxY - size.height - gap, width: size.width, height: size.height)
    }

    private func show(_ slip: WorkSlip?) {
        guard let slip else { return takeDown() }
        if let host { host.rootView = WorkSlipView(slip: slip) } else { hang(slip) }
        // Where "Next" was there may be "Stop" now.
        let names = slip.buttons.map(\.name)
        if names != self.names { calmDown() }
        self.names = names
    }

    private func hang(_ slip: WorkSlip) {
        guard let frame = Self.frame(on: drawings.displays(), pointer: drawings.pointer()) else { return }
        let panel = NSPanel.clear(frame: frame, level: .slip, isClickThrough: true), host = FirstClickHost(rootView: WorkSlipView(slip: slip))
        panel.title = "Wisp at work"
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setFrame(frame, display: false)
        (self.panel, self.host) = (panel, host)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        place.opened(panel)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.arrival
            panel.animator().alphaValue = 1
        }
    }

    private func takeDown() {
        calming?.cancel()
        place.closed()
        panel?.close()
        (panel, host, names, isCalm) = (nil, nil, [], false)
    }

    private func calmDown() {
        calming?.cancel()
        isCalm = false
        calming = Task { [weak self] in
            // Sleeping only fails when other buttons have come, or the slip has gone.
            do { try await Task.sleep(for: Self.calm) } catch { return }
            if !Task.isCancelled { self?.isCalm = true }
        }
    }

    /// While a step may use the real mouse, it gets no click. Pass what is about to be stored.
    private func letThrough(isLending: Bool? = nil) { panel?.ignoresMouseEvents = !isCalm || (isLending ?? drawings.isLending) && !drawings.isReflexing }

    /// Its display may be gone, or have another size.
    private func hangAnew() {
        guard let panel, let frame = Self.frame(on: drawings.displays(), pointer: CGPoint(x: panel.frame.midX, y: panel.frame.midY)) else { return }
        panel.setFrame(frame, display: true)
        place.opened(panel)
    }
}
