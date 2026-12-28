import AppKit
import SwiftUI
import WispVideo

/// What the buttons above a board need to make a film of it.
struct BoardFilm {
    let films: FilmDesk
    let board: OpenBoard.ID
    /// Called with whether it is to be silent.
    let onMake: (Bool) -> Void

    /// What the slip beside the buttons can take up at most.
    static let slipRoom: CGFloat = 420

    @MainActor var hasSlip: Bool { films.films[board] != nil }
}

/// How far the film is, on a slip beside the row of buttons. Nothing on the board moves for it.
struct FilmProgress: View {
    let film: BoardFilm
    @ObservedObject var films: FilmDesk

    var body: some View {
        if let progress = films.films[film.board] {
            FilmSlip(progress, onCancel: { films.cancel(film.board) }, onShow: { NSWorkspace.shared.activateFileViewerSelecting([$0]) })
        }
    }
}
