import SwiftUI
import WispCanvas
import WispCore

extension [ShelfEntry] {
    /// What a row is called, after its first sheet.
    var shelfRow: String { "row \(first?.id.uuidString ?? "")" }
}

/// Up to three sheets that stand on one inked line, with their names below it.
struct ShelfRow: View {
    @ObservedObject var model: ShelfModel
    let sheets: [ShelfEntry]

    private static let plank = Pen(weight: 2.6, wobble: 0.8, entry: 0.4, exit: 0.3, taper: 40)
    private static let gap: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(sheets) { ShelfSheet(model: model, entry: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            // The line of a shelf, drawn by the same pen as everything on the sheets.
            InkRule(pen: Self.plank, seed: sheets.first?.title ?? "").fill(Theme.ink.ink.opacity(0.6).color)
                .frame(height: 4).offset(y: ShelfPictures.largest.height - 1).padding(.horizontal, -10)
        }
    }
}

private struct ShelfSheet: View {
    @ObservedObject var model: ShelfModel
    let entry: ShelfEntry
    @State private var picture: CGImage?
    @State private var isHovered = false
    @State private var outcome = ExportButtons.Outcome.none

    init(model: ShelfModel, entry: ShelfEntry) {
        self.model = model
        self.entry = entry
        _picture = State(initialValue: model.pictures.known(entry))
    }

    private var isSelected: Bool { model.selected == entry.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { model.open(entry) } label: { paper }
                .buttonStyle(.plain)
                .accessibilityLabel("\(entry.title), \(entry.kind) board")
                .accessibilityHint("Opens it again")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                // The buttons below only show under the pointer, and VoiceOver has none.
                .accessibilityAction(named: "Copy") { export(.copy) }
                .accessibilityAction(named: "Save as a picture") { export(.png) }
                .accessibilityAction(named: "Delete") { model.delete(entry) }
            caption.padding(.top, 9)
        }
        .frame(width: ShelfPictures.largest.width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .task(id: entry) { picture = await model.pictures.picture(of: entry) }
        .onDisappear { picture = nil }  // hundreds of pictures would fill the memory
    }

    private func export(_ way: BoardExport.Way) {
        Task { Announcer.announce(await model.export(entry, way) ?? way.success) }
    }

    private var paper: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if let picture {
                Image(decorative: picture, scale: ShelfPictures.scale)
                    .shadow(color: Theme.plum.opacity(0.2), radius: 3, y: 1)
                    .overlay { if isSelected || isHovered { ring.padding(-4) } }
            }
        }
        .frame(width: ShelfPictures.largest.width, height: ShelfPictures.largest.height)
        .contentShape(Rectangle())
    }

    private var ring: some View {
        InkFrame(radius: 11, pen: Pen(weight: isSelected ? 3 : 1.6), seed: "ring").fill(Theme.ink.accent.color)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail).help(entry.title)
            HStack(spacing: 4) {
                if case let .failed(reason) = outcome {
                    Text(reason).font(Theme.captionFont).foregroundStyle(Theme.ink.coral.ink.color).lineLimit(2).help(reason)
                } else {
                    if entry.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.ink.coral.ink.color).accessibilityLabel("Pinned")
                    }
                    Text(entry.date.formatted(date: .omitted, time: .shortened)).panelCaption()
                }
                Spacer(minLength: 0)
                buttons.opacity(isHovered || isSelected || outcome != .none ? 1 : 0)
            }
            .frame(height: 28)
        }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            ExportButtons(outcome: $outcome) { await model.export(entry, $0) }
            Button { model.delete(entry) } label: { Image(systemName: "trash").boardButton() }
                .buttonStyle(.plain).help("Delete this board").accessibilityLabel("Delete this board")
        }
    }
}
