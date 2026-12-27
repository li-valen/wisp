import SwiftUI

/// Copy and save, above a board and on the shelf. The symbol becomes a check mark for a moment when it worked.
struct ExportButtons: View {
    enum Outcome: Equatable {
        case none
        case done(BoardExport.Way)
        case failed(String)
    }

    /// Belongs to the view around the buttons, because the reason for a failure has its place next to them.
    @Binding var outcome: Outcome
    /// Whether there is math that can be copied as LaTeX, too.
    var hasLaTeX = false
    let onExport: (BoardExport.Way) async -> String?
    /// Read here and not handed in, so that it is right as soon as another folder is picked.
    @AppStorage(AppState.boardFolderKey) private var folder = AppState.standardBoardFolder.path

    private static let checkTime: Duration = .milliseconds(1500)
    /// Long enough to read a sentence.
    private static let problemTime: Duration = .seconds(6)

    var body: some View {
        HStack(spacing: BoardButtons.gap) {
            if hasLaTeX {
                button("Copy as LaTeX", isDone: outcome == .done(.latex)) { .latex } face: {
                    Text("TeX").font(.system(size: 10, weight: .bold, design: .serif))
                }
            }
            button("Copy this board", isDone: outcome == .done(.copy)) { .copy } face: { Image(systemName: "doc.on.doc") }
            button(Self.saving(in: folder), isDone: isSaved) {
                NSEvent.modifierFlags.contains(.option) ? .pdf : .png
            } face: {
                Image(systemName: "square.and.arrow.down")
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

    /// The picture is not in the folder for downloads or on the desktop, where most people look first.
    static func saving(in folder: String) -> String { "Save as a picture in \(AppState.shortPath(folder)). Hold Option for a PDF" }

    private var isSaved: Bool { outcome == .done(.png) || outcome == .done(.pdf) }
    private var isProblem: Bool { if case .failed = outcome { true } else { false } }

    private func button(
        _ name: String, isDone: Bool, way: @escaping () -> BoardExport.Way, @ViewBuilder face: () -> some View
    ) -> some View {
        let face = face()
        return Button { export(way()) } label: {
            Group { if isDone { InkDot(color: Theme.sage, side: 16, sign: .check) } else { face } }.boardButton()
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
            let isFile = way == .png || way == .pdf
            Announcer.announce(problem ?? (isFile ? "\(way.success) in \(AppState.shortPath(folder))" : way.success))
        }
    }
}

extension BoardExport.Way {
    /// What VoiceOver says when it worked.
    var success: String {
        switch self {
        case .copy, .latex: "Copied"
        case .png, .pdf: "Saved"
        }
    }
}

/// Why a board was not copied or saved, or what a copy lacks, on a slip of paper.
struct ExportProblem: View {
    let reason: String

    var body: some View {
        Text(reason)
            .font(Theme.captionFont)
            .foregroundStyle(Theme.ink.coral.ink.color)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 10)
            .frame(height: BoardButtons.height)
            .background(Theme.ink.paper.color, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.ink.paperEdge.color, lineWidth: 1))
            .help(reason)
    }
}

extension Drawings {
    /// Copies or saves a board that is on the screen. Returns what went wrong.
    func export(_ id: OpenBoard.ID, _ way: BoardExport.Way) async -> String? {
        guard let board = boards.first(where: { $0.id == id }) else { return nil }
        return await onExport?(board, way) ?? nil
    }
}
