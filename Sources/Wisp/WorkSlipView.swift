import AppKit
import SwiftUI
import WispCanvas

/// The same paper and ink as "Do it for me". Always as large as this, whatever stands on it, so a new line never changes its shape.
struct WorkSlipView: View {
    /// Of its window, with room for the rim and the shadow.
    static let size = CGSize(width: 330, height: 44)

    let slip: WorkSlip
    /// The button under the pointer.
    var hovered: Int?

    static let paper = TornPaper(size: size, seed: "work")
    private static let ember = EmberDrawing(size: CGSize(width: 11, height: 14.5), weight: 1.3)
    private static let margin: CGFloat = 13, spacing: CGFloat = 8
    /// Around the words of a button. That belongs to it, too.
    private static let air: CGFloat = 5, smallestButton: CGFloat = 24, sign: CGFloat = 15
    /// The same as `Theme.labelFont`.
    private static let font = NSFont.systemFont(ofSize: 14, weight: .semibold)

    var body: some View {
        ZStack {
            TornPaperView(paper: Self.paper)
            Self.paper.line.fill(Theme.plum)
            HStack(spacing: Self.spacing) {
                EmberArt(drawing: Self.ember)
                words
                if slip.isDone { InkGlyphView(glyph: .check, side: 19, color: Theme.sage).padding(.trailing, Self.air).accessibilityHidden(true) }
                ForEach(Array(slip.buttons.enumerated()), id: \.offset) { index, button in
                    WorkSlipButton(button: button, isHovered: hovered == index).frame(width: Self.width(of: button))
                }
            }
            .padding(.leading, Self.margin)
            .padding(.trailing, Self.margin - Self.air)
            .offset(y: -2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// The paper stays, and the next line fades in where the last one was.
    private var words: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: slip.words)
                .font(Theme.labelFont)
                .foregroundStyle(Theme.plum)
                .lineLimit(1)
                .truncationMode(.tail)
                .id(slip.words)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.12), value: slip.words)
    }

    // MARK: - Where the buttons are

    /// Which button is there, counted from the left edge of the window. Each goes from the top to the tear, so it is easy to hit.
    static func button(at place: CGPoint, of buttons: [WorkSlip.Button]) -> Int? {
        guard (0...size.height).contains(place.y) else { return nil }
        var right = size.width - margin + air
        for (index, button) in buttons.enumerated().reversed() {
            let left = right - width(of: button)
            if (left - spacing / 2 ..< right + spacing / 2).contains(place.x) { return index }
            right = left - spacing
        }
        return nil
    }

    private static func width(of button: WorkSlip.Button) -> CGFloat {
        let ink = button.sign == nil ? ceil((button.name as NSString).size(withAttributes: [.font: font]).width) : sign
        return max(smallestButton, ink + 2 * air)
    }

    static let signSide = sign
}

/// The window takes the clicks, and VoiceOver presses it here.
private struct WorkSlipButton: View {
    let button: WorkSlip.Button
    let isHovered: Bool

    var body: some View {
        Button(action: button.press) {
            face
                .fixedSize()
                .frame(maxWidth: .infinity, minHeight: 26)
                .background { RoundedRectangle(cornerRadius: 6).fill(Theme.apricot.opacity(isHovered ? 0.55 : 0)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(button.name)
    }

    @ViewBuilder private var face: some View {
        if let sign = button.sign {
            InkGlyphView(glyph: sign, side: WorkSlipView.signSide)
        } else {
            Text(verbatim: button.name)
                .font(Theme.labelFont)
                .foregroundStyle(Theme.plum)
                .overlay(alignment: .bottom) { InkSwash().fill(Theme.coral).frame(height: 4).offset(y: 3) }
        }
    }
}

// MARK: - The last steps

/// Hangs under the slip while the pointer is on it. As high as it has lines.
struct WorkStepsView: View {
    private static let row: CGFloat = 21, margin = NSEdgeInsets(top: 11, left: 17, bottom: 13, right: 16)
    private static let papers = (0...WorkNews.mostSteps).map { TornPaper(size: size(for: $0), seed: "steps") }

    let steps: [WorkNews.Step]

    static func size(for count: Int) -> CGSize {
        CGSize(width: WorkSlipView.size.width - 24, height: margin.top + CGFloat(count) * row + margin.bottom)
    }

    var body: some View {
        let size = Self.size(for: steps.count), paper = Self.papers[min(steps.count, WorkNews.mostSteps)]
        ZStack {
            TornPaperView(paper: paper)
            paper.line.fill(Theme.plum)
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    HStack(spacing: 8) {
                        Text(verbatim: step.words).font(Theme.bodyFont).foregroundStyle(Theme.plum).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        mark(of: step.state).frame(width: 15)
                    }
                    .frame(height: Self.row)
                }
            }
            .padding(EdgeInsets(top: Self.margin.top, leading: Self.margin.left, bottom: Self.margin.bottom, trailing: Self.margin.right))
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func mark(of state: WorkNews.Step.State) -> some View {
        switch state {
        case .underWay: InkDot(color: Theme.coral, side: 9).accessibilityLabel("now")
        case .done: InkGlyphView(glyph: .check, side: 15, color: Theme.sage).accessibilityLabel("done")
        case .failed: InkGlyphView(glyph: .cross, side: 12, color: Theme.coral).accessibilityLabel("did not work")
        }
    }
}
