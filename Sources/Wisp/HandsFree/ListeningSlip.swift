import SwiftUI
import WispCanvas

/// The slip under the menu bar for as long as Wisp listens without a key: the same paper and ink as that of a task, and smaller. On its left stands whether the
/// microphone is open, and how loud it is there.
struct ListeningSlip: View {
    /// Of its window, with room for the rim and the shadow. The cross has a window of its own at the right end, and all the rest lets clicks through.
    static let size = CGSize(width: 268, height: 40)
    static let crossSide: CGFloat = 30
    private static let paper = TornPaper(size: size, seed: "listening")
    private static let margin: CGFloat = 12

    @ObservedObject var board: ListeningBoard

    var body: some View {
        if let news = board.news { slip(news) }
    }

    private func slip(_ news: ListeningNews) -> some View {
        ZStack {
            TornPaperView(paper: Self.paper)
            Self.paper.line.fill(Theme.plum)
            HStack(spacing: 7) {
                OpenSign(isOpen: news.isMicrophoneOpen)
                LevelBars(level: board.level, isOpen: news.isMicrophoneOpen)
                Text(verbatim: news.line)
                    .font(news.words.isEmpty ? Theme.labelFont : Theme.bodyFont)
                    .foregroundStyle(Theme.plum)
                    .lineLimit(1)
                    .truncationMode(.head)  // the last words are the news
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, Self.margin)
            .padding(.trailing, Self.crossSide + 4)
            .offset(y: -2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement(children: .combine)
    }
}

/// Coral for as long as sound comes in. Without that it is empty and crossed out.
private struct OpenSign: View {
    let isOpen: Bool

    var body: some View {
        ZStack {
            Circle().fill(isOpen ? Theme.coral : Theme.cream)
            Circle().strokeBorder(isOpen ? Theme.plum : Theme.ash, lineWidth: 1.2)
            InkGlyphView(glyph: .microphone, side: 14, color: isOpen ? Theme.cream : Theme.ash)
            if !isOpen { Capsule().fill(Theme.ash).frame(width: 1.6, height: 20).rotationEffect(.degrees(-45)) }
        }
        .frame(width: 22, height: 22)
        .accessibilityLabel(isOpen ? "The microphone is on" : "The microphone is off")
    }
}

/// Moves with whatever the microphone hears.
private struct LevelBars: View {
    private static let shares = [0.55, 1, 0.75, 0.4], highest = 17.0, least = 3.0

    let level: Double, isOpen: Bool

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(Self.shares.enumerated()), id: \.offset) { _, share in
                Capsule()
                    .fill(isOpen ? Theme.coral : Theme.ash)
                    .frame(width: 3, height: Self.least + (Self.highest - Self.least) * share * level)
            }
        }
        .frame(width: 20, height: Self.highest)
        .animation(.easeOut(duration: 0.1), value: level)
        .accessibilityHidden(true)
    }
}

/// Ends it. The only place of the slip that takes a click.
struct ListeningCross: View {
    let press: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: press) {
            InkGlyphView(glyph: .cross, side: 14, color: Theme.plum)
                .frame(width: 22, height: 22)
                .background { RoundedRectangle(cornerRadius: 6).fill(Theme.apricot.opacity(isHovered ? 0.55 : 0)) }
                .frame(width: ListeningSlip.crossSide, height: ListeningSlip.size.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .offset(y: -2)
        .accessibilityLabel("Stop listening")
    }
}
