import SwiftUI
import WispCanvas

/// The small ring at the place that the companion points at, in the manner of the marks.
struct SpotRing: View {
    let tint: MarkTint
    let isMotionReduced: Bool
    /// How much of it is drawn. Nil draws it when it appears.
    var progress: Double?
    @State private var isDrawn = false

    private static let radius: CGFloat = 14
    private static let length = 0.28
    /// How far the end runs past the start, as a part of the way around.
    private static let start = Angle.degrees(-125)

    var body: some View {
        let part = progress ?? (isDrawn || isMotionReduced ? 1 : 0)
        let ring = Circle().trim(from: 0, to: part)
        ZStack {
            Circle().fill(tint.ink.color.opacity(0.09 * part))
            ForEach([9, 5, 2] as [CGFloat], id: \.self) { ring.stroke(tint.ink.color.opacity(0.07), style: line($0)) }
            ring.stroke(tint.ink.color.opacity(0.92), style: line(0))
        }
        .rotationEffect(Self.start)
        .frame(width: Self.radius * 2, height: Self.radius * 2)
        .onAppear { withAnimation(.easeOut(duration: Self.length)) { isDrawn = true } }
    }

    private func line(_ extra: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: 2.3 + extra, lineCap: .round) }
}

extension View {
    /// The small label of a mark: white and bold on coral, without an outline. The canvas draws the same with its own pen.
    func markLabel(_ tint: MarkTint) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return self.font(.system(size: 14, weight: .bold))
            .foregroundStyle(tint.words.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                shape.fill(tint.ink.color).background {
                    ForEach([4.5, 3, 1.5] as [CGFloat], id: \.self) { shape.inset(by: -$0).fill(tint.ink.color.opacity(0.07)) }
                }
            }
    }
}
