import Foundation

/// What the natural voice is built from. Tests put stand-ins here.
@MainActor
struct VoiceParts {
    let store: VoiceStore
    let loadGuard: LoadGuard
    /// Why this Mac cannot run the voice, or nil.
    let problem: () -> String?
    /// Where missing files come from. Gets whether the person asked for them just now.
    let makeSource: (Bool) -> any VoiceDownloading
    let makeVoice: (URL) -> any SentenceVoice
    let makeOutput: () -> any SpeechOutput

    static func standard() -> VoiceParts {
        let store = VoiceStore(files: VoiceFileList.files.filter(KokoroRoute.forThisMac.needs))
        return VoiceParts(
            store: store,
            loadGuard: LoadGuard(folder: store.folder),
            problem: { VoiceSupport.problem() },
            makeSource: { HuggingFace(isUserWaiting: $0) },
            makeVoice: { KokoroVoice(folder: $0) },
            makeOutput: { SpeechPlayer(sampleRate: KokoroVoice.sampleRate) }
        )
    }
}

/// Core ML can end the whole app while it loads a model. This counts loads that never came to an end, so that Wisp does not
/// quit again and again right after it opens.
struct LoadGuard {
    /// One can also be a Mac that was switched off at that moment.
    private static let allowed = 2

    private let note: URL

    init(folder: URL) { note = folder.appending(path: "loading") }

    var allowsLoading: Bool { count < Self.allowed }

    func loadingStarts() throws { try Data(String(count + 1).utf8).write(to: note, options: .atomic) }

    func loadingEnded() throws {
        guard FileManager.default.fileExists(atPath: note.path) else { return }
        try FileManager.default.removeItem(at: note)
    }

    private var count: Int {
        guard let text = try? String(contentsOf: note, encoding: .utf8) else { return 0 }  // no load is going on
        return Int(text) ?? 0
    }
}

/// Says what went wrong in words for the panel. FluidAudio's own messages can quote an answer, so they are never shown.
enum VoiceProblem {
    static func message(for error: Error) -> String {
        switch error {
        case let error as VoiceFileError: return error.localizedDescription
        case let error as URLError where [.expensive, .constrained].contains(error.networkUnavailableReason):
            return "The natural voice was not fetched, because this connection is a hotspot or saves data."
        case let error as URLError where [.dataNotAllowed, .notConnectedToInternet].contains(error.code):
            return "The natural voice could not be fetched, because there is no connection for the download."
        case is URLError: return "The download of the natural voice was cut off."
        case let error as CocoaError where error.code == .fileWriteOutOfSpace:
            return "There is not enough space on this Mac for the natural voice."
        case is CocoaError: return "The files of the natural voice could not be saved."
        default: return "The natural voice could not be loaded."
        }
    }
}
