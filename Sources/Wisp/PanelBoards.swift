import AppKit
import SwiftUI

/// The boards that Wisp kept: how to get to them, whether new ones are kept, and where saved pictures go.
struct BoardsSection: View {
    let state: AppState
    @ObservedObject private var shelf: BoardShelf
    @AppStorage private var isKeeping: Bool
    @AppStorage private var folder: String

    init(state: AppState) {
        self.state = state
        shelf = state.shelf
        _isKeeping = AppStorage(wrappedValue: true, Switch.boards.rawValue, store: state.defaults)
        _folder = AppStorage(wrappedValue: AppState.standardBoardFolder.path, AppState.boardFolderKey, store: state.defaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(count).frame(maxWidth: .infinity, alignment: .leading)
                Button("Boards") { shelf.onShow?("") }.buttonStyle(PillStyle(seed: "Boards"))
            }
            Toggle(isOn: $isKeeping) { Text(Switch.boards.title).frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(InkSwitchStyle())
            HStack(alignment: .firstTextBaseline) {
                Text("Pictures are saved in \(place)").panelCaption()
                Spacer()
                Button("Change", action: chooseFolder).buttonStyle(.plain).font(Theme.captionFont).underline()
                    .accessibilityLabel("Change the folder for pictures")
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

    private var place: String { (folder as NSString).abbreviatingWithTildeInPath }

    /// Picking a folder here also tells macOS that Wisp may use it, so saving never has to ask.
    private func chooseFolder() {
        let picker = NSOpenPanel()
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
