import SwiftUI
import WispCanvas
import WispVisuals

/// How far the film of a board is, on a slip of paper to the left of the buttons above the board. The board itself stays as it is.
///
/// It keeps its width while the film is made, so the button to end it stays under the pointer.
public struct FilmSlip: View {
    private enum Size {
        /// The height of the row of buttons next to it.
        static let height: CGFloat = 28
        static let making: CGFloat = 252
        static let mostForAReason: CGFloat = 380
        static let line: CGFloat = 78
    }

    private static let theme = CanvasTheme.light

    private let progress: VideoProgress
    private let onCancel: () -> Void
    private let onShow: (URL) -> Void

    /// `onCancel` also takes a result away. `onShow` shows the file in the Finder.
    public init(_ progress: VideoProgress, onCancel: @escaping () -> Void, onShow: @escaping (URL) -> Void) {
        (self.progress, self.onCancel, self.onShow) = (progress, onCancel, onShow)
    }

    public var body: some View {
        content
            .font(.system(size: 12))
            .foregroundStyle(Self.theme.ink.color)
            .lineLimit(1)
            .padding(.leading, 12)
            .padding(.trailing, 3)
            .frame(height: Size.height)
            .background(Self.theme.paper.color, in: Capsule())
            .overlay(Capsule().strokeBorder(Self.theme.paperEdge.color, lineWidth: 1))
    }

    @ViewBuilder private var content: some View {
        switch progress {
        case .waiting: making("Waiting for the other video", 0)
        case let .making(part): making("Making the video", part)
        case let .done(file):
            HStack(spacing: 7) {
                check
                Text("Video saved")
                Button("Show") { onShow(file) }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(Self.theme.coral.ink.color)
                    .help("Show it in the Finder")
                close("Close")
            }
        case let .failed(reason):
            HStack(spacing: 5) {
                Text(reason).foregroundStyle(Self.theme.coral.ink.color).truncationMode(.middle).frame(maxWidth: Size.mostForAReason).fixedSize().help(reason)
                close("Close")
            }
        case .cancelled: EmptyView()
        }
    }

    private func making(_ words: String, _ part: Double) -> some View {
        HStack(spacing: 8) {
            Text(words).fixedSize()
            Spacer(minLength: 0)
            if case .making = progress {
                ProgressInk(part: part, theme: Self.theme).frame(width: Size.line, height: 10)
                    .accessibilityElement()
                    .accessibilityLabel(words)
                    .accessibilityValue("\(Int((part * 100).rounded())) percent")
            }
            close("Stop making the video")
        }
        .frame(width: Size.making - 15)
    }

    private var check: some View {
        ZStack {
            Circle().fill(Self.theme.sage.tint.color)
            Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Self.theme.onTint.color)
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }

    private func close(_ name: String) -> some View {
        Button(action: onCancel) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 24, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .foregroundStyle(Self.theme.softInk.color)
            .help(name)
            .accessibilityLabel(name)
    }
}

/// A line that the pen draws from left to right as the film gets done, over a faint one that shows where it will end.
private struct ProgressInk: View {
    let part: Double
    let theme: CanvasTheme

    var body: some View {
        Canvas { context, size in
            let route = [CGPoint(x: 2, y: size.height / 2), CGPoint(x: size.width - 2, y: size.height / 2)]
            let line = StageStroke.line(route, StageStroke.Grip(weight: 3.4, wobble: 1.4, entry: 0.7, exit: 0.7, taper: 8), seed: "film")
            context.fill(Path(line.path()), with: .color(theme.paper.mixed(with: theme.ink, by: 0.13).color))
            context.fill(Path(line.path(upTo: max(0, min(1, part)))), with: .color(theme.accent.color))
        }
    }
}
