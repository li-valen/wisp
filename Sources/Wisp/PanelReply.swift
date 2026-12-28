import SwiftUI
import WispCanvas

/// The last answer, if there was one, and a way to forget everything that was asked.
struct ConversationSection: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(state.lastReply.isEmpty ? "No answer yet" : "Last answer").panelCaption()
                if !state.lastReply.isEmpty { LastAnswerButtons(state: state) }
                Spacer()
                Button("Forget conversation", action: state.clearHistory)
                    .buttonStyle(.plain)
                    .font(Theme.captionFont)
                    .underline()
            }
            ForgetWarning(shelf: state.shelf, diary: state.diary)
            if !state.lastReply.isEmpty {
                AskedQuestion(words: state.lastQuestion)
                AnswerText(answer: state.lastReply)
            }
        }
    }
}

/// An answer. A long one scrolls: it is cut through the middle of a line and fades out, so that it never looks finished when
/// it is not, and an arrow leads on.
struct AnswerText: View {
    enum Cut {
        /// Of a line in `Theme.bodyFont`.
        static let lineHeight: CGFloat = 16
        static let height = lineHeight * 10.5
        static let fade: CGFloat = 24
        /// How far the arrow goes. The last full line stays in sight.
        static let page = lineHeight * 8

        /// An answer that only just does not fit gets the half line more instead of an arrow.
        static func height(for text: CGFloat) -> CGFloat { text <= height + lineHeight / 2 ? text : height }

        /// The page to go to next, when the text has been scrolled up by `offset`.
        static func nextPage(after offset: CGFloat) -> Int { Int((max(offset, 0) + lineHeight) / page) + 1 }
    }

    private static let space = "reply"

    let answer: String
    /// Where the text is in the part that shows.
    @State private var text = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    private var height: CGFloat { Cut.height(for: text.height) }
    private var hasMore: Bool { text.maxY > height + 1 }
    private var hasEarlier: Bool { text.minY < -1 }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView { reply }
                // A new answer gets a scroll view of its own, which starts at its first line. The height stays until it is measured.
                .id(answer)
                .coordinateSpace(name: Self.space)
                // A scroll view has no height of its own, so it follows the text up to a limit.
                .frame(height: height)
                .mask { fade }
                .overlay(alignment: .bottomTrailing) { if hasMore { arrow(scroller) } }
        }
    }

    private var reply: some View {
        Text(answer)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .top) { pages }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }, action: { text = $0 })
    }

    /// Nothing to see, only places to scroll to.
    private var pages: some View {
        VStack(spacing: 0) {
            ForEach(0...Int(text.height / Cut.page), id: \.self) { Color.clear.frame(height: Cut.page).id($0) }
        }
        .accessibilityHidden(true)
    }

    /// Fades the text out at each end where it goes on.
    private var fade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [hasEarlier ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: Cut.fade)
            Color.black
            LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Cut.fade)
        }
    }

    private func arrow(_ scroller: ScrollViewProxy) -> some View {
        Button {
            let page = min(Cut.nextPage(after: -text.minY), Int(text.height / Cut.page))
            withAnimation(isMotionReduced ? nil : .easeOut(duration: 0.2)) { scroller.scrollTo(page, anchor: .top) }
        } label: {
            MoreMark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Scroll down")
    }
}

/// An inked arrow on a dab of paper: there is more below.
struct MoreMark: View {
    static let side: CGFloat = 20

    var body: some View {
        ZStack {
            InkPatch(radius: Self.side / 2).fill(Theme.ink.card.color)
            InkGlyphView(glyph: .down, side: 14).offset(y: 0.5)
            InkFrame(radius: Self.side / 2, pen: Pen(weight: 1.2, wobble: 0.3, overshoot: 5, drift: 0.3, detail: 3), seed: "more")
                .fill(Theme.ink.ink.color)
        }
        .frame(width: Self.side, height: Self.side)
        .contentShape(Circle())
    }
}
