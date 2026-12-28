import SwiftUI
import WispCanvas

/// The questions that were kept, by day like a diary, the newest first.
struct DiaryView: View {
    static let size = CGSize(width: 680, height: 640)
    static let margin: CGFloat = 28

    @ObservedObject var model: DiaryModel

    var body: some View {
        VStack(spacing: 0) {
            DiaryHeader(model: model)
            if model.days.isEmpty { DiaryEmpty(model: model) } else { questions }
            DiaryFooter(model: model, diary: model.diary)
        }
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.ink.ink.color)
        .tint(Theme.coral)
        // The same as behind the boards on the shelf.
        .background(Theme.ink.ink.opacity(0.07).over(Theme.ink.paper).color)
        .clipShape(RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    private var questions: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.days) { day in
                        Text(day.title).font(.system(size: 15, weight: .bold, design: .serif)).accessibilityAddTraits(.isHeader)
                            .padding(.top, day.id == model.days.first?.id ? 0 : 18)
                            .padding(.bottom, 6)
                        ForEach(day.entries) { DiaryEntryView(model: model, entry: $0) }
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 20)
            }
            .onChange(of: model.selection?.id) { _, id in if let id { scroller.scrollTo(id) } }
            // What was opened by a key may reach below the edge.
            .onChange(of: model.selection.map(model.isOpen)) { if let id = model.selection?.id { scroller.scrollTo(id) } }
        }
    }
}

private struct DiaryHeader: View {
    @ObservedObject var model: DiaryModel

    var body: some View {
        HStack(spacing: 14) {
            Text("Questions")
                .font(Theme.titleFont)
                .overlay(alignment: .bottomLeading) {
                    InkSwash().fill(Theme.ink.accent.color).frame(width: 38, height: 5).offset(y: 4).accessibilityHidden(true)
                }
            InkTextField(hint: "Find a word in a question or an answer", text: $model.search, seed: "search") { _ = model.handle(.open) }
            Button(action: model.onClose) { InkGlyphView(glyph: .cross, side: 17).frame(width: 24, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Close")
        }
        .padding(.leading, DiaryView.margin)
        .padding(.trailing, 20)
        .frame(height: 64)
    }
}

private struct DiaryFooter: View {
    @ObservedObject var model: DiaryModel
    @ObservedObject var diary: Diary

    var body: some View {
        HStack(spacing: 10) {
            if model.isConfirming { confirmation } else { summary }
        }
        .padding(.horizontal, DiaryView.margin)
        .frame(height: 44)
        .background(alignment: .top) { PanelDivider(seed: "questions") }
    }

    private var count: Int { diary.book.entries.count }

    @ViewBuilder private var summary: some View {
        Text(notes.joined(separator: " ")).panelCaption().lineLimit(2)
        if let deleted = model.deleted {
            Text(deleted).panelCaption()
            Button("Undo", action: model.undo).buttonStyle(PillStyle(seed: "Undo"))
        }
        Spacer(minLength: 0)
        if count + diary.unreadable > 0 {
            Button("Delete all") { model.isConfirming = true }.buttonStyle(.plain).font(Theme.captionFont).underline()
        }
    }

    private var notes: [String] {
        let damaged = diary.unreadable == 0 ? nil : diary.unreadable == 1 ? "1 file could not be read." : "\(diary.unreadable) files could not be read."
        let kept = count == 0 ? nil : "\(DiaryWording.count(count))."
        let hint = model.days.isEmpty || model.deleted != nil ? nil : "Click one to ask it again."
        return [kept, hint, damaged, diary.problem].compactMap { $0 }
    }

    @ViewBuilder private var confirmation: some View {
        Text(DiaryWording.clearing(count, unreadable: diary.unreadable)).lineLimit(1)
        Spacer(minLength: 0)
        Button("Keep") { model.isConfirming = false }.buttonStyle(PillStyle(seed: "Keep"))
        Button("Delete all", action: model.deleteAll).buttonStyle(PillStyle(isProminent: true, seed: "Delete"))
    }
}

private struct DiaryEmpty: View {
    @ObservedObject var model: DiaryModel

    var body: some View {
        VStack(spacing: 10) {
            Text(model.search.isEmpty ? "No questions yet" : "Nothing with “\(model.search)” in it").font(.system(size: 17, weight: .bold, design: .serif))
            Text(model.search.isEmpty ? "Ask Wisp something, and it stands here when the answer is over." : "The search looks at the questions, the answers and the steps.")
                .panelCaption()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
