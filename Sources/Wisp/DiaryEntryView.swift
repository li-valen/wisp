import SwiftUI
import WispCanvas
import WispCore

/// One question: when it was asked, the beginning of the answer, and how it ended. A click asks it again, and the arrow opens the rest.
struct DiaryEntryView: View {
    private enum Layout {
        static let time: CGFloat = 66
        /// Three buttons.
        static let tools = BoardButtons.button.width * 3 + 4
        /// From the top of a button to that of the first line, so that the middle of both is the same.
        static let toolsAboveText: CGFloat = 5
        static let padding = CGSize(width: 12, height: 9)
        static let ring: CGFloat = 2
        /// Of a question and of an answer that are not open.
        static let lines = 2
        static let copiedTime: Duration = .milliseconds(1500)
    }

    @ObservedObject var model: DiaryModel
    let entry: DiaryEntry
    @State private var isHovered = false
    @State private var isCopied = false
    @State private var isQuestionCut = false
    @State private var isAnswerCut = false

    private var isOpen: Bool { model.isOpen(entry) }
    private var isSelected: Bool { model.selection?.id == entry.id }
    private var hasMore: Bool { isOpen || !entry.steps.isEmpty || isQuestionCut || isAnswerCut }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button { model.ask(entry) } label: { page }
                .buttonStyle(.plain)
                .accessibilityHint("Puts it into the question field")
                .accessibilityAction(named: "Copy") { copy() }
                .accessibilityAction(named: "Delete") { model.delete(entry) }
            tools
        }
        .padding(.horizontal, Layout.padding.width)
        .padding(.vertical, Layout.padding.height)
        .background { if isSelected || isHovered { card } }
        // The times stand under the title of the day, and the card reaches past it. Its ring has room, or the edge would cut it off when a
        // key brings it into sight.
        .padding(.horizontal, -Layout.padding.width)
        .padding(.vertical, Layout.ring)
        .onHover { isHovered = $0 }
    }

    private var card: some View {
        ZStack {
            InkPatch(radius: 11).fill(Theme.ink.card.color)
            InkFrame(radius: 11, pen: Pen(weight: isSelected ? 3 : 1.6), seed: "ring").fill(Theme.ink.accent.color)
        }
    }

    // MARK: - What it says

    private var page: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(entry.date.formatted(date: .omitted, time: .shortened)).panelCaption().monospacedDigit()
                .frame(width: Layout.time, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                CutText(text: Text(entry.question).fontWeight(.semibold), lines: isOpen ? nil : Layout.lines, isCut: $isQuestionCut)
                if let answer = entry.answer { CutText(text: Text(answer), lines: isOpen ? nil : Layout.lines, isCut: $isAnswerCut) }
                if isOpen, !entry.steps.isEmpty { DiarySteps(entry: entry).padding(.vertical, 4) }
                if let outcome = entry.outcome { end(outcome) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }

    private func end(_ outcome: String) -> some View {
        HStack(spacing: 6) {
            InkDot(color: entry.visibleEnding.color).accessibilityHidden(true)
            Text(outcome).panelCaption()
        }
        .padding(.top, 1)
    }

    // MARK: - What can be done with it

    private var tools: some View {
        HStack(spacing: 2) {
            Group {
                Button(action: copy) {
                    Group { if isCopied { InkDot(color: Theme.sage, side: 16, sign: .check) } else { Image(systemName: "doc.on.doc") } }.boardButton()
                }
                .help("Copy the question, the answer and the steps")
                Button { model.delete(entry) } label: { Image(systemName: "trash").boardButton() }.help("Delete this question")
            }
            .opacity(isHovered || isSelected || isCopied ? 1 : 0)
            Button { model.toggle(entry) } label: {
                InkGlyphView(glyph: .down, side: 15).rotationEffect(.degrees(isOpen ? 180 : 0)).boardButton()
            }
            .opacity(hasMore ? 1 : 0)
            .disabled(!hasMore)
            .accessibilityLabel(isOpen ? "Show less" : "Show all of it")
        }
        .buttonStyle(.plain)
        .frame(width: Layout.tools, alignment: .trailing)
        .padding(.top, -Layout.toolsAboveText)
        .task(id: isCopied) {
            guard isCopied else { return }
            // It only fails when the row is gone.
            do { try await Task.sleep(for: Layout.copiedTime) } catch { return }
            isCopied = false
        }
    }

    private func copy() {
        isCopied = model.copy(entry)
        Announcer.announce(isCopied ? "Copied" : "The clipboard did not take it.")
    }
}

/// The first lines of a text, or all of it. Tells whether something is left out.
private struct CutText: View {
    let text: Text
    let lines: Int?
    @Binding var isCut: Bool
    @State private var shown: CGFloat = 0
    @State private var whole: CGFloat = 0

    var body: some View {
        text.lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { shown = $0 }
            .background(alignment: .top) {
                text.fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { whole = $0 }
            }
            .onChange(of: whole > shown + 1) { isCut = $1 }
    }
}

/// What Wisp did, one step under the other.
private struct DiarySteps: View {
    let entry: DiaryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if entry.steps.count >= DiaryEntry.mostSteps { Text("The last \(entry.steps.count) steps:").panelCaption() }
            ForEach(Array(entry.steps.enumerated()), id: \.offset) { row($1) }
        }
    }

    private func row(_ step: DiaryEntry.Step) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            InkGlyphView(glyph: step.state == .done ? .check : .cross, side: 12)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                .accessibilityLabel(step.state == .done ? "Done" : "Not done")
            // As one text, so that the reason stands behind the last word also when a long name goes over two lines.
            (Text(step.sentence) + fate(of: step)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fate(of step: DiaryEntry.Step) -> Text {
        guard let fate = entry.fate(of: step) else { return Text("") }
        return Text("  \(fate)").font(Theme.captionFont).foregroundStyle(Theme.ink.softInk.color)
    }
}

private extension DiaryEntry.Ending {
    var color: Color {
        switch self {
        case .answered: Theme.sage
        case .interrupted, .stopped, .declined, .unanswered, .tookTooLong, .inUse: Theme.apricot
        case .brokeOff, .nothingDone, .didNotWork: Theme.coral
        }
    }
}
