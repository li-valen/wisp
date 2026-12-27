import SwiftUI
import WispCanvas
import WispCore

/// The shelf: every board that Wisp drew, as small sheets of paper that stand in rows, newest first.
struct ShelfView: View {
    static let size = CGSize(width: 776, height: 640)
    static let margin: CGFloat = 28

    @ObservedObject var model: ShelfModel

    var body: some View {
        VStack(spacing: 0) {
            ShelfHeader(model: model)
            if model.days.isEmpty { ShelfEmpty(model: model) } else { sheets }
            ShelfFooter(model: model)
        }
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.ink.ink.color)
        .tint(Theme.coral)
        // A little darker than paper, so that the sheets stand out.
        .background(Theme.ink.ink.opacity(0.07).over(Theme.ink.paper).color)
        .clipShape(RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    private var sheets: some View {
        ScrollViewReader { scroller in
            ScrollView {
                // Every row by itself, so that only those in sight are drawn. A day of study has dozens.
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(model.days) { day in
                        Text(day.title).font(.system(size: 15, weight: .bold, design: .serif)).accessibilityAddTraits(.isHeader)
                            .padding(.top, day.id == model.days.first?.id ? 0 : 12)
                        ForEach(day.rows, id: \.shelfRow) { ShelfRow(model: model, sheets: $0) }
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 20)
            }
            .onChange(of: model.selected) { _, id in
                // Only rows have names while they are out of sight.
                if let row = model.days.flatMap(\.rows).first(where: { $0.contains { $0.id == id } }) { scroller.scrollTo(row.shelfRow) }
            }
        }
    }
}

// MARK: - Above and below

private struct ShelfHeader: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        HStack(spacing: 14) {
            Text("Boards")
                .font(Theme.titleFont)
                .overlay(alignment: .bottomLeading) {
                    InkSwash().fill(Theme.ink.accent.color).frame(width: 38, height: 5).offset(y: 4).accessibilityHidden(true)
                }
            InkTextField(hint: "Find a word on any board", text: $model.search, seed: "search") { _ = model.handle(.open) }
            Button(action: model.onClose) { InkGlyphView(glyph: .cross, side: 17).frame(width: 24, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Close")
        }
        .padding(.leading, ShelfView.margin)
        .padding(.trailing, 20)
        .frame(height: 64)
    }
}

private struct ShelfFooter: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        HStack(spacing: 10) {
            if model.isConfirming { confirmation } else { summary }
        }
        .padding(.horizontal, ShelfView.margin)
        .frame(height: 44)
        .background(alignment: .top) { PanelDivider(seed: "shelf") }
    }

    private var count: Int { model.shelf.entries.count }
    private var everything: ShelfClearing { ShelfClearing(boards: count, unreadable: model.shelf.unreadable) }

    @ViewBuilder private var summary: some View {
        Text(notes.joined(separator: " ")).panelCaption()
        if let deleted = model.deleted {
            Text(deleted).panelCaption().lineLimit(1)
            Button("Undo", action: model.undo).buttonStyle(PillStyle(seed: "Undo"))
        }
        Spacer(minLength: 0)
        if everything.count > 0 {
            Button(everything.offer) { model.isConfirming = true }.buttonStyle(.plain).font(Theme.captionFont).underline()
        }
    }

    private var notes: [String] {
        let unreadable = model.shelf.unreadable
        let kept = count == 0 ? [] : [count == 1 ? "1 board." : "\(count) boards."]
        let damaged = unreadable == 0 ? [] : [unreadable == 1 ? "1 file could not be read." : "\(unreadable) files could not be read."]
        let off = model.isKeeping ? [] : ["New boards are not kept: the switch in the panel is off."]
        return kept + damaged + off + [model.problem, model.shelf.problem].compactMap { $0 }
    }

    @ViewBuilder private var confirmation: some View {
        Text(everything.question).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button(everything.count == 1 ? "Keep it" : "Keep them") { model.isConfirming = false }.buttonStyle(PillStyle(seed: "Keep"))
        Button(everything.count == 1 ? "Delete it" : "Delete all", action: model.deleteAll).buttonStyle(PillStyle(isProminent: true, seed: "Delete"))
    }
}

/// The words around deleting everything, which depend on what there is.
struct ShelfClearing: Equatable {
    let boards: Int
    let unreadable: Int

    var count: Int { boards + unreadable }

    /// On the button that asks the question.
    var offer: String {
        switch (boards, unreadable) {
        case (0, 1): "Delete the file"
        case (0, _): "Delete the files"
        case (1, 0): "Delete the board"
        default: "Delete all boards"
        }
    }

    var question: String {
        let sheets = boards == 1 ? "this board" : boards == 2 ? "both boards" : "all \(boards) boards"
        let files = unreadable == 1 ? "the file that could not be read" : "the \(unreadable) files that could not be read"
        let all = [boards > 0 ? sheets : nil, unreadable > 0 ? files : nil].compactMap { $0 }.joined(separator: " and ")
        return "Delete \(all)? \(count == 1 ? "It" : "They") cannot be brought back."
    }
}

private struct ShelfEmpty: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        VStack(spacing: 10) {
            Text(model.search.isEmpty ? "No boards yet" : "No board has “\(model.search)” on it").font(.system(size: 17, weight: .bold, design: .serif))
            Text(model.search.isEmpty ? "Ask Wisp to draw something, and it stands here when the answer is over." : "The search looks at titles and at every word on a board.")
                .panelCaption()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
