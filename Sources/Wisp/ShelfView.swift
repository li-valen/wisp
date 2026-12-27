import SwiftUI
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
        .foregroundStyle(Theme.plum)
        .tint(Theme.coral)
        // A little darker than paper, so that the sheets stand out.
        .background(Theme.plum.opacity(0.07))
        .background(Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    private var sheets: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(model.days) { day in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(day.title).font(Theme.titleFont).accessibilityAddTraits(.isHeader)
                            ForEach(day.rows, id: \.first?.id) { ShelfRow(model: model, sheets: $0) }
                        }
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 20)
            }
            .onChange(of: model.selected) { _, id in
                if let id { scroller.scrollTo(id) }
            }
        }
    }
}

// MARK: - Above and below

private struct ShelfHeader: View {
    @ObservedObject var model: ShelfModel
    @FocusState private var isSearching: Bool

    var body: some View {
        HStack(spacing: 14) {
            Text("Boards").font(.system(size: 19, weight: .bold, design: .serif))
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).opacity(0.6).accessibilityHidden(true)
                TextField("Find a word on any board", text: $model.search).textFieldStyle(.plain).focused($isSearching)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").opacity(0.5) }
                        .buttonStyle(.plain).accessibilityLabel("Clear the search")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Theme.cream, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.plum.opacity(0.16), lineWidth: 1))
            Button(action: model.onClose) { Image(systemName: "xmark").boardButton() }.buttonStyle(.plain).accessibilityLabel("Close")
        }
        .padding(.leading, ShelfView.margin)
        .padding(.trailing, 16)
        .frame(height: 58)
        .onAppear { isSearching = true }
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
        .background(alignment: .top) { PanelDivider() }
    }

    private var count: Int { model.shelf.entries.count }

    @ViewBuilder private var summary: some View {
        Text(notes.joined(separator: " ")).panelCaption()
        if let deleted = model.deleted {
            Text("Deleted “\(deleted.title)”.").panelCaption().lineLimit(1)
            Button("Undo", action: model.undo).buttonStyle(PillStyle())
        }
        Spacer(minLength: 0)
        if count + model.shelf.unreadable > 0 {
            Button("Delete all boards") { model.isConfirming = true }.buttonStyle(.plain).font(Theme.captionFont).underline()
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
        let damaged = model.shelf.unreadable > 0 ? ", and the files that could not be read" : ""
        Text("Delete \(count == 1 ? "this board" : "all \(count) boards")\(damaged)? They cannot be brought back.").fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button("Keep them") { model.isConfirming = false }.buttonStyle(PillStyle())
        Button("Delete all", action: model.deleteAll).buttonStyle(PillStyle(isProminent: true))
    }
}

private struct ShelfEmpty: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        VStack(spacing: 10) {
            Text(model.search.isEmpty ? "No boards yet" : "No board has “\(model.search)” on it").font(Theme.titleFont)
            Text(model.search.isEmpty ? "Ask Wisp to draw something, and it stands here when the answer is over." : "The search looks at titles and at every word on a board.")
                .panelCaption()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
