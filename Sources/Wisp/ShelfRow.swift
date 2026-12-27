import SwiftUI
import WispCore

/// Up to three sheets that stand on one inked line, with their names below it.
struct ShelfRow: View {
    @ObservedObject var model: ShelfModel
    let sheets: [ShelfEntry]

    private static let gap: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(sheets) { ShelfSheet(model: model, entry: $0).id($0.id) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            Plank().fill(Theme.plum.opacity(0.55)).frame(height: Plank.thickness).offset(y: ShelfPictures.largest.height)
                .padding(.horizontal, -8)
        }
    }
}

/// The line that the sheets stand on, thinner at its ends like a stroke of the pen.
private struct Plank: Shape {
    static let thickness: CGFloat = 3

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + 1))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + 0.6), control: CGPoint(x: rect.midX * 0.8, y: rect.minY - 0.4))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + 1), control: CGPoint(x: rect.midX * 1.2, y: rect.maxY + 1.6))
        path.closeSubpath()
        return path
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
            caption.padding(.top, 9)
        }
        .frame(width: ShelfPictures.largest.width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .task(id: entry) { picture = await model.pictures.picture(of: entry) }
        .onDisappear { picture = nil }  // hundreds of pictures would fill the memory
    }

    private var paper: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if let picture {
                let size = CGSize(width: CGFloat(picture.width) / 2, height: CGFloat(picture.height) / 2)
                let edge = RoundedRectangle(cornerRadius: 8, style: .continuous)
                Image(decorative: picture, scale: 2)
                    .shadow(color: Theme.plum.opacity(0.2), radius: 3, y: 1)
                    .overlay(edge.inset(by: -3).stroke(Theme.coral, lineWidth: isSelected ? 3 : isHovered ? 1.5 : 0))
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: ShelfPictures.largest.width, height: ShelfPictures.largest.height)
        .contentShape(Rectangle())
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(1).truncationMode(.tail).help(entry.title)
            HStack(spacing: 4) {
                if case let .failed(reason) = outcome {
                    Text(reason).font(Theme.captionFont).foregroundStyle(Theme.warning).lineLimit(2).help(reason)
                } else {
                    if entry.isPinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.warning).accessibilityLabel("Pinned") }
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
