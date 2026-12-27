import SwiftUI

/// Draws a diagram and brings each change in with motion.
///
///     DiagramView(laidOut: DiagramLayout.layout(diagram, in: size, typesetter: math), typesetter: math)            // streaming
///     DiagramView(laidOut: DiagramLayout.layout(diagram, in: size, typesetter: math).settled(), typesetter: math)  // done
///
/// Hand it a new layout whenever the diagram changes: new arrows draw on, what moved glides, and nothing waits. It draws
/// nothing between changes. Pass `progress` for a still, such as a test or a picture.
public struct DiagramView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let laidOut: LaidOutDiagram
    private let typesetter: any DiagramTypesetter
    private let progress: DiagramProgress?
    private let theme: DiagramTheme?

    /// `typesetter` must be the one the layout was made with. Without a theme, the view follows light and dark mode.
    public init(
        laidOut: LaidOutDiagram, typesetter: any DiagramTypesetter = PlainTypesetter(), progress: DiagramProgress? = nil,
        theme: DiagramTheme? = nil
    ) {
        self.laidOut = laidOut
        self.typesetter = typesetter
        self.progress = progress
        self.theme = theme
    }

    public var body: some View {
        let theme = theme ?? (colorScheme == .dark ? .dark : .light)
        Group {
            if let progress {
                DiagramCanvas(scene: .still(laidOut, progress), typesetter: typesetter, theme: theme)
            } else {
                MovingDiagram(laidOut: laidOut, typesetter: typesetter, theme: theme, isReduced: reduceMotion)
            }
        }
        .frame(width: laidOut.size.width, height: laidOut.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(laidOut.spokenSummary)
    }
}

/// Runs a clock only while something moves.
private struct MovingDiagram: View {
    let laidOut: LaidOutDiagram
    let typesetter: any DiagramTypesetter
    let theme: DiagramTheme
    let isReduced: Bool

    @State private var motion: DiagramMotion?
    @State private var isMoving = true

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isMoving)) { timeline in
            if let motion {
                let now = isMoving ? timeline.date.timeIntervalSinceReferenceDate : .infinity
                DiagramCanvas(scene: motion.scene(at: now, isReduced: isReduced), typesetter: typesetter, theme: theme)
            } else {
                Color(cgColor: theme.paper.cgColor)
            }
        }
        .onChange(of: laidOut, initial: true) { _, next in
            let now = Date.timeIntervalSinceReferenceDate
            motion = motion?.advanced(to: next, at: now) ?? DiagramMotion(next, at: now)
            isMoving = true
        }
        .task(id: laidOut) {
            guard let end = motion?.end else { return }
            try? await Task.sleep(for: .seconds(max(0, end - Date.timeIntervalSinceReferenceDate) + 0.03))
            if !Task.isCancelled { isMoving = false }
        }
    }
}

private struct DiagramCanvas: View {
    let scene: DiagramScene
    let typesetter: any DiagramTypesetter
    let theme: DiagramTheme

    var body: some View {
        Canvas(opaque: true) { context, _ in
            context.withCGContext { DiagramPainter(theme: theme, scene: scene, typesetter: typesetter, cg: $0).paint() }
        }
    }
}

extension LaidOutDiagram {
    /// What VoiceOver says for the whole picture: the title, every map, and the faces that commute.
    public var spokenSummary: String {
        let names = Dictionary(objects.map { ($0.id, PlainLatex.readable($0.latex)) }, uniquingKeysWith: { first, _ in first })
        let lone = objects.map(\.id).filter { id in !arrows.contains { $0.id.from == id || $0.id.to == id } }.compactMap { names[$0] }
        let maps = arrows.map { arrow in
            let ends = (names[arrow.id.from] ?? "", names[arrow.id.to] ?? "")
            guard arrow.kind != .equal else { return "\(ends.0) equals \(ends.1)" }
            let label = arrow.id.latex.isEmpty ? "a map" : PlainLatex.readable(arrow.id.latex)
            return "\(label) from \(ends.0) to \(ends.1)" + arrow.kind.spokenNote
        }
        let commuting = faces.map { $0.ids.compactMap { names[$0] }.joined(separator: ", ") + " commutes" }
        return ([title.map { PlainLatex.readable($0.latex) } ?? "Diagram"] + lone + maps + commuting).joined(separator: ". ") + "."
    }
}

private extension MapKind {
    var spokenNote: String {
        switch self {
        case .plain, .equal: return ""
        case .mono: return ", one to one"
        case .epi: return ", onto"
        case .iso: return ", an isomorphism"
        case .dashed: return ", dashed"
        }
    }
}
