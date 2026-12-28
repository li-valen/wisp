import SwiftUI
import WispCanvas

/// A part that scrolls. Where it goes on it fades out, so that it never looks finished when it is not, and an arrow leads on.
struct InkScroll<Content: View>: View {
    /// A place to scroll to. Each part has its own, because an answer scrolls inside of the panel.
    private struct Stop: Hashable {
        let part: String
        let number: Int
    }

    /// Tells this part from others that it may be in.
    let name: String
    /// Between two stops.
    let step: CGFloat
    var arrowPlace = Alignment.bottomTrailing
    /// How far below this part the arrow is, so that it hides nothing in it.
    var arrowDrop: CGFloat = 0
    /// The stop to go to next, when it was scrolled down by the first number and as much as the second is in sight.
    let next: (CGFloat, CGFloat) -> Int
    @ViewBuilder let content: Content

    /// Where the content is in the part that shows, and how high that is.
    @State private var place = CGRect.zero
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    private var hasMore: Bool { place.maxY > height + 1 }
    private var hasEarlier: Bool { place.minY < -1 }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                content
                    .background(alignment: .top) { stops }
                    .onGeometryChange(for: CGRect.self, of: { [name] in $0.frame(in: .named(name)) }, action: { place = $0 })
            }
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(name: name)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            .mask { ScrollFade(isAbove: hasEarlier, isBelow: hasMore) }
            .overlay(alignment: arrowPlace) { if hasMore { arrow(scroller).offset(y: arrowDrop) } }
        }
    }

    /// Nothing to see, only places to scroll to.
    private var stops: some View {
        VStack(spacing: 0) {
            ForEach(0 ... last, id: \.self) { Color.clear.frame(height: step).id(Stop(part: name, number: $0)) }
        }
        .accessibilityHidden(true)
    }

    private var last: Int { Int(place.height / step) }

    private func arrow(_ scroller: ScrollViewProxy) -> some View {
        Button {
            let stop = Stop(part: name, number: min(next(-place.minY, height), last))
            withAnimation(isMotionReduced ? nil : .easeOut(duration: 0.2)) { scroller.scrollTo(stop, anchor: .top) }
        } label: {
            MoreMark()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Scroll down")
    }
}

/// Lets what scrolls fade out at each end where it goes on.
private struct ScrollFade: View {
    private static let height: CGFloat = 24

    let isAbove: Bool
    let isBelow: Bool

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [isAbove ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
            Color.black
            LinearGradient(colors: [.black, isBelow ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
        }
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
