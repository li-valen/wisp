import Foundation
import WispEars

/// What the model for hearing is built from. Tests put stand-ins here.
@MainActor
struct EarModelParts {
    let store: VoiceStore
    let loadGuard: LoadGuard
    let modelFolder: URL
    /// Why this Mac cannot run it, or nil.
    let problem: () -> String?
    /// Where missing files come from. Gets whether the person asked for them just now.
    let makeSource: (Bool) -> any VoiceDownloading
    /// Has read something once when it is done.
    let load: @Sendable (URL) async throws -> any SpeechReading

    static func standard(_ kind: ParakeetKind = .european) -> EarModelParts {
        let list = EarFileList.of(kind), folder = EarFileList.standardFolder(for: kind), store = VoiceStore(folder: folder, files: list.files)
        return EarModelParts(
            store: store, loadGuard: LoadGuard(folder: folder), modelFolder: folder.appending(path: list.modelFolder, directoryHint: .isDirectory),
            problem: { VoiceSupport.isAppleSilicon ? nil : "Hearing with Parakeet needs a Mac with Apple silicon." },
            makeSource: { PieceDownload(source: HuggingFace(isUserWaiting: $0)) },
            load: { try await Parakeet(folder: $0, kind: kind).rehearsed() }
        )
    }
}

/// Says what went wrong in words for the panel. FluidAudio's own messages can quote what was said, so they are never shown.
enum EarProblem {
    static func message(for error: Error) -> String {
        switch error {
        case let error as VoiceFileError: return error.localizedDescription
        case let error as URLError where [.expensive, .constrained].contains(error.networkUnavailableReason):
            return "The model for hearing was not fetched, because this connection is a hotspot or saves data."
        case let error as URLError where [.dataNotAllowed, .notConnectedToInternet].contains(error.code):
            return "The model for hearing could not be fetched, because there is no connection for the download."
        case is URLError: return "The download of the model for hearing was cut off."
        case let error as CocoaError where error.code == .fileWriteOutOfSpace: return "There is not enough space on this Mac for the model for hearing."
        case is CocoaError: return "The files of the model for hearing could not be saved."
        default: return "The model for hearing could not be loaded."
        }
    }
}
