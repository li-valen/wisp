import SwiftUI
import WispCanvas

/// Copy and save, above a board and on the shelf. The symbol becomes a check mark for a moment when it worked.
struct ExportButtons: View {
    enum Outcome: Equatable {
        case none
        case done(BoardExport.Way)
        case failed(String)
    }

    /// Belongs to the view around the buttons, because the reason for a failure has its place next to them.
    @Binding var outcome: Outcome
    let onExport: (BoardExport.Way) async -> String?

    private static let checkTime: Duration = .milliseconds(1500)
    /// Long enough to read a sentence.
    private static let problemTime: Duration = .seconds(6)

    var body: some View {
        HStack(spacing: 2) {
            button("doc.on.doc", "Copy this board", isDone: outcome == .done(.copy)) { .copy }
            button("square.and.arrow.down", "Save as a picture. Hold Option for a PDF", isDone: isSaved) {
                NSEvent.modifierFlags.contains(.option) ? .pdf : .png
            }
            .accessibilityAction(named: "Save as a PDF") { export(.pdf) }
        }
        .task(id: outcome) {
            guard outcome != .none else { return }
            // Waiting only fails when something newer is shown, which then has its own time.
            do { try await Task.sleep(for: isProblem ? Self.problemTime : Self.checkTime) } catch { return }
            outcome = .none
        }
    }

    private var isSaved: Bool { outcome == .done(.png) || outcome == .done(.pdf) }
    private var isProblem: Bool { if case .failed = outcome { true } else { false } }

    private func button(_ symbol: String, _ name: String, isDone: Bool, way: @escaping () -> BoardExport.Way) -> some View {
        Button { export(way()) } label: {
            if isDone {
                Image(systemName: "checkmark.circle.fill").boardButton().foregroundStyle(Theme.plum, Theme.sage)
            } else {
                Image(systemName: symbol).boardButton()
            }
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(isDone ? "Done" : name)
    }

    private func export(_ way: BoardExport.Way) {
        Task {
            outcome = .none
            let problem = await onExport(way)
            outcome = problem.map(Outcome.failed) ?? .done(way)
            Announcer.announce(problem ?? (way == .copy ? "Copied" : "Saved"))
        }
    }
}

/// Why a board was not copied or saved, on a slip of paper.
struct ExportProblem: View {
    let reason: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = CanvasTheme.resolved(for: colorScheme)
        Text(reason)
            .font(Theme.captionFont)
            .foregroundStyle(theme.coral.ink.color)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 10)
            .frame(height: BoardCard.buttons.height)
            .background(theme.paper.color, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.paperEdge.color, lineWidth: 1))
            .help(reason)
    }
}

extension Image {
    /// The symbols above a board and on the shelf.
    func boardButton() -> some View {
        font(.system(size: 12, weight: .semibold)).frame(width: 27, height: 26).contentShape(Rectangle())
    }
}

extension Drawings {
    /// Copies or saves a board that is on the screen. Returns what went wrong.
    func export(_ id: OpenBoard.ID, _ way: BoardExport.Way) async -> String? {
        guard let board = boards.first(where: { $0.id == id }) else { return nil }
        return await onExport?(board, way) ?? nil
    }
}
