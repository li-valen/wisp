import SwiftUI
import WispPlayer

/// The one row of buttons above a board. Whatever a feature lets people do with a board goes in here, and `count` has to know of it.
/// One that only some boards have goes to the left end, so that the others are always in the same place.
struct BoardButtons: View {
    /// The same for a button above a board and for one on the shelf.
    nonisolated static let button = CGSize(width: 27, height: 26)
    nonisolated static let gap: CGFloat = 2
    private static let edge: CGFloat = 3
    static let height: CGFloat = 28

    let isPinned: Bool
    let hasLaTeX: Bool
    /// Whether something on it moves, which can be seen once more.
    var hasMotion = false
    /// Knows what the button for that is called. Nil for a plane.
    var player: StagePlayer?
    var onReplay: () -> Void = {}
    /// The films of this board, if one can be made.
    var film: BoardFilm?
    let onPin: () -> Void
    let onClose: () -> Void
    let onExport: (BoardExport.Way) async -> String?
    @State var outcome: ExportButtons.Outcome

    private static func count(hasLaTeX: Bool, hasMotion: Bool, hasFilm: Bool) -> Int { 4 + (hasLaTeX ? 1 : 0) + (hasMotion ? 1 : 0) + (hasFilm ? 1 : 0) }

    /// How wide the row is. A click beside it goes to what is behind the board.
    static func width(hasLaTeX: Bool, hasMotion: Bool = false, hasFilm: Bool = false) -> CGFloat {
        let count = CGFloat(count(hasLaTeX: hasLaTeX, hasMotion: hasMotion, hasFilm: hasFilm))
        return count * button.width + (count - 1) * gap + edge * 2
    }

    var body: some View {
        HStack(spacing: 8) {
            if case let .failed(reason) = outcome { ExportProblem(reason: reason) }
            if let film { FilmProgress(film: film, films: film.films) }
            row.frame(width: Self.width(hasLaTeX: hasLaTeX, hasMotion: hasMotion, hasFilm: film != nil), height: Self.height)
        }
    }

    private var row: some View {
        HStack(spacing: Self.gap) {
            if hasMotion { play.foregroundStyle(Theme.ink.ink.color) }
            if let film {
                BoardButton(symbol: "film", name: "Make a video. Hold Option for one without sound") { film.onMake(NSEvent.modifierFlags.contains(.option)) }
                    .foregroundStyle(Theme.ink.ink.color)
            }
            ExportButtons(outcome: $outcome, hasLaTeX: hasLaTeX, onExport: onExport).foregroundStyle(Theme.ink.ink.color)
            BoardButton(symbol: isPinned ? "pin.fill" : "pin", name: isPinned ? "Unpin this board" : "Keep this board open", action: onPin)
                .foregroundStyle(isPinned ? Theme.ink.coral.ink.color : Theme.ink.ink.color)
            BoardButton(symbol: "xmark", name: "Close this board", action: onClose).foregroundStyle(Theme.ink.ink.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink.paper.color, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.ink.paperEdge.color, lineWidth: 1))
    }

    @ViewBuilder private var play: some View {
        if let player { StagePlayButton(player: player, action: onReplay) } else { BoardButton(symbol: "play", name: "Play it again", action: onReplay) }
    }
}

private struct BoardButton: View {
    let symbol: String
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol).boardButton() }
            .buttonStyle(.plain)
            .help(name)
            .accessibilityLabel(name)
    }
}

/// "Open animation" until somebody has seen it, and "Play again" from then on.
private struct StagePlayButton: View {
    @ObservedObject var player: StagePlayer
    let action: () -> Void

    var body: some View { BoardButton(symbol: "play", name: player.playName, action: action) }
}

extension View {
    /// The symbols above a board and on the shelf.
    func boardButton() -> some View {
        font(.system(size: 12, weight: .semibold))
            .frame(width: BoardButtons.button.width, height: BoardButtons.button.height)
            .contentShape(Rectangle())
    }
}
