import AppKit
import SwiftUI
import WispCanvas
import WispCore

/// What Wisp was told to remember, under More, with a cross for each. What is crossed off stays in its place until the list is closed, so
/// that nothing moves under the pointer and one more click brings it back.
struct MemorySection: View {
    let state: AppState
    @ObservedObject private var memory: Memory

    init(state: AppState) {
        self.state = state
        memory = state.memory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Remembered")
            if let problem = memory.problem { MemoryProblem(text: problem, memory: memory) }
            if !memory.listed.isEmpty {
                MemoryCard { rows }
                Text(Self.lasting).panelCaption()
            } else if memory.isReadable {
                Text(Self.example).panelCaption()
            }
        }
        .background { Reveal(isWanted: memory.isAskedFor, onDone: memory.shown) }
        .onDisappear(perform: memory.closed)
    }

    static let example = "Nothing yet. Say “remember that I use Arc”, or “remember that in Mail I sign with Best, Sam”."
    static let lasting = "Forget conversation leaves these alone."

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !memory.listed.facts.isEmpty { rows(memory.listed.facts.map(Remembered.Place.fact)) }
            ForEach(memory.listed.apps, id: \.app.name) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("In \(entry.app.name)").panelCaption()
                    rows(entry.notes.map { .note($0, app: entry.app.name) })
                }
            }
        }
    }

    private func rows(_ places: [Remembered.Place]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(places, id: \.self) { place in
                MemoryRow(text: place.said, day: place.day, isCrossedOff: memory.isCrossedOff(place)) { state.toggleMemory(place) }
            }
        }
    }
}

/// A slip of paper with an inked edge, like the fields of the panel.
private struct MemoryCard<Content: View>: View {
    private static var radius: CGFloat { 10 }
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background {
                InkPatch(radius: Self.radius).fill(Theme.ink.card.color).offset(x: 0.8, y: 1.1)
                InkFrame(radius: Self.radius, pen: Pen(weight: 1.3), seed: "memory").fill(Theme.ink.ink.color)
            }
    }
}

private struct MemoryRow: View {
    let text: String
    let day: String?
    let isCrossedOff: Bool
    let onToggle: () -> Void

    /// Wide enough for "Undo", so that the text keeps its lines.
    private static let buttonWidth: CGFloat = 32
    private static let crossSide: CGFloat = 14
    /// Between the ink of the cross and the edge of its square, so that the ink ends where "Undo" does.
    private static let crossInset: CGFloat = 3.7

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(text)
                    .strikethrough(isCrossedOff)
                    .foregroundStyle((isCrossedOff ? Theme.ink.softInk : Theme.ink.ink).color)
                    .fixedSize(horizontal: false, vertical: true)
                if let day { Text("Said on \(day)").strikethrough(isCrossedOff).panelCaption() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Easier to hit than it looks, up to the rows above and below.
            Button(action: onToggle) { label.frame(width: Self.buttonWidth, alignment: .trailing).contentShape(Rectangle().inset(by: -3)) }
                .buttonStyle(.plain)
                .help(isCrossedOff ? "Remember it again" : "Forget this")
                .accessibilityLabel(isCrossedOff ? "Remember “\(text)” again" : "Forget “\(text)”")
        }
    }

    @ViewBuilder private var label: some View {
        if isCrossedOff {
            Text("Undo").font(Theme.captionFont).underline()
        } else {
            InkGlyphView(glyph: .cross, side: Self.crossSide, color: Theme.ink.softInk.color)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                .offset(x: Self.crossInset)
        }
    }
}

/// The file cannot be read, or the last change could not be written.
private struct MemoryProblem: View {
    let text: String
    let memory: Memory

    var body: some View {
        HStack(alignment: .top, spacing: MarkColumn.gap) {
            FailedMark().markColumn().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(text).font(Theme.captionFont).fixedSize(horizontal: false, vertical: true)
                if let file = memory.fileToShow {
                    HStack(spacing: 8) {
                        Button("Show the file") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.buttonStyle(PillStyle(seed: "Show the file"))
                        Button("Start over", action: memory.startOver).buttonStyle(PillStyle(seed: "Start over"))
                    }
                }
            }
        }
    }
}

/// Scrolls the panel once until what is in front of it is in sight, or its beginning if it is long. On a laptop the end of the panel is below
/// the edge.
private struct Reveal: NSViewRepresentable {
    let isWanted: Bool
    let onDone: () -> Void

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard isWanted else { return }
        // It has its place only after this pass.
        DispatchQueue.main.async { [weak view] in
            guard let view, let clip = view.enclosingScrollView?.contentView else { return }
            view.window?.layoutIfNeeded()
            let whole = view.convert(view.bounds, to: clip.documentView)
            let height = min(whole.height, clip.bounds.height)
            clip.documentView?.scrollToVisible(CGRect(x: whole.minX, y: whole.minY, width: whole.width, height: height))
            onDone()
        }
    }
}
