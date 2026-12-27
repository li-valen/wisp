import AppKit
import SwiftUI

/// How to get to the boards that Wisp kept, and to those that were forgotten just now.
struct BoardsSection: View {
    @ObservedObject var shelf: BoardShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(count).frame(maxWidth: .infinity, alignment: .leading)
                Button("Boards") { shelf.onShow?("") }.buttonStyle(PillStyle(seed: "Boards"))
            }
            if let forgotten = shelf.forgotten { ForgottenRow(summary: forgotten.summary, onUndo: shelf.undoForgetting) }
        }
    }

    private var count: String {
        switch shelf.entries.count {
        case 0: "No boards kept yet"
        case 1: "1 board kept"
        case let count: "\(count) boards kept"
        }
    }
}

/// Where saved pictures of boards go.
struct PictureFolderRow: View {
    let state: AppState
    @AppStorage private var folder: String

    init(state: AppState) {
        self.state = state
        _folder = AppStorage(wrappedValue: AppState.standardBoardFolder.path, AppState.boardFolderKey, store: state.defaults)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Pictures are saved in \(AppState.shortPath(folder))").panelCaption()
            Spacer()
            Button("Change", action: chooseFolder).buttonStyle(.plain).font(Theme.captionFont).underline()
                .accessibilityLabel("Change the folder for pictures")
        }
    }

    /// Picking a folder here also tells macOS that Wisp may use it, so saving never has to ask.
    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.appearance = NSAppearance(named: .aqua)  // the system would make it dark on a Mac in dark mode
        (picker.canChooseDirectories, picker.canChooseFiles, picker.canCreateDirectories) = (true, false, true)
        picker.directoryURL = state.boardFolder
        picker.message = "Where should Wisp save pictures of boards?"
        picker.prompt = "Choose"
        NSApp.activate()
        picker.begin { [state] answer in
            if answer == .OK, let folder = picker.url { state.boardFolder = folder }
        }
    }
}
