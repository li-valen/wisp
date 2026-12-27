import SwiftUI

/// A board on its sheet of paper.
///
/// Give it a new layout whenever the board grows. New parts are drawn on, known ones glide to their new place, and the view
/// costs nothing once it is still.
public struct BoardView: View {
    private let laidOut: LaidOutBoard
    private let progress: Double?
    private let showsPaper: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced
    /// The ink keeps the largest room it has had, so that nothing is cut off while a sheet shrinks around it.
    @State private var inkSize: CGSize

    /// - Parameters:
    ///   - progress: A fixed moment for a still picture, from 0 (nothing yet) to 1 (done). Nil plays every arrival live.
    ///   - showsPaper: False leaves the background to the view behind.
    public init(laidOut: LaidOutBoard, progress: Double? = nil, showsPaper: Bool = true) {
        self.laidOut = laidOut
        self.progress = progress
        self.showsPaper = showsPaper
        _inkSize = State(initialValue: laidOut.size)
    }

    /// Paper that is needed for something new is there right away. It only takes its time to shrink.
    private var isGrowing: Bool { laidOut.size.width >= inkSize.width && laidOut.size.height >= inkSize.height }

    public var body: some View {
        let theme = CanvasTheme.resolved(for: colorScheme)
        ZStack(alignment: .topLeading) {
            if showsPaper {
                Paper(theme: theme)
                    .frame(width: laidOut.size.width, height: laidOut.size.height)
                    .animation(isMotionReduced ? nil : .easeOut(duration: isGrowing ? InkMotion.unroll : InkMotion.glide), value: laidOut.size)
            }
            InkStage(source: laidOut, theme: theme, size: inkSize, progress: progress)
                .frame(width: inkSize.width, height: inkSize.height)
                .allowsHitTesting(false)
        }
        .frame(width: laidOut.size.width, height: laidOut.size.height, alignment: .topLeading)
        .onChange(of: laidOut.size) { _, size in
            inkSize = CGSize(width: max(inkSize.width, size.width), height: max(inkSize.height, size.height))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(laidOut.spokenSummary)
        .accessibilityAddTraits(.isImage)
    }
}

/// Drawn once and kept, since it never changes while the board does.
private struct Paper: View {
    let theme: CanvasTheme

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: CanvasTheme.cornerRadius, style: .continuous)
        sheet
            .fill(LinearGradient(colors: [theme.paper.color, theme.paperShade.color], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(sheet.strokeBorder(theme.paperEdge.color, lineWidth: 1))
    }
}

extension LaidOutBoard {
    /// What VoiceOver says for the whole drawing.
    var spokenSummary: String {
        let names = Dictionary(nodes.map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first })
        let steps = nodes.map { node -> String in
            let next = edges.filter { $0.from == node.id }.compactMap { names[$0.to] }
            return next.isEmpty ? node.text : "\(node.text), leads to \(next.joined(separator: " and "))"
        }
        let columns = columns.map { "\($0.title?.text ?? ""): \($0.items.map(\.label.text).joined(separator: ", "))" }
        let values = bars.map { "\($0.label.text) \($0.valueLabel.text)" } + (plot?.dots.compactMap(\.label?.text) ?? [])
        let axes = [("Across", plot?.xName), ("Up", plot?.yName)].compactMap { way, name in name.map { "\(way): \($0.text)" } }
        return ([title?.text ?? ""] + steps + columns + axes + values).filter { !$0.isEmpty }.joined(separator: ". ")
    }
}
