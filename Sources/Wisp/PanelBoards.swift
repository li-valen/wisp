import AppKit
import SwiftUI

/// The way to what Wisp kept: the boards, and the questions if the person wants those.
struct KeptRow: View {
    @ObservedObject var shelf: BoardShelf
    @ObservedObject var diary: Diary

    var body: some View {
        HStack(spacing: 8) {
            Text("Kept").frame(maxWidth: .infinity, alignment: .leading)
            Button(Self.name("board", shelf.entries.count)) { shelf.onShow?("") }.buttonStyle(PillStyle(seed: "Boards"))
            if diary.isOn { Button(Self.name("question", diary.book.entries.count)) { diary.onShow?() }.buttonStyle(PillStyle(seed: "Questions")) }
        }
    }

    static func name(_ thing: String, _ count: Int) -> String {
        switch count {
        case 0: "\(thing.capitalized)s"
        case 1: "1 \(thing)"
        default: "\(count) \(thing)s"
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
            Button("Change", action: chooseFolder).panelLink()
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
