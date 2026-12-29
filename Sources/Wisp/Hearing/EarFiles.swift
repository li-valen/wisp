import Foundation
import WispEars

extension EarFileList {
    static func of(_ kind: ParakeetKind) -> EarFileList { kind == .english ? english : european }

    /// The list is part of the program, so a line that cannot be read is a mistake in it. The self-test reads it, too.
    var files: [VoiceFile] {
        do { return try parse() } catch { preconditionFailure(error.localizedDescription) }
    }

    func parse() throws -> [VoiceFile] { try VoiceFile.list(text, of: repository, revisions: ["r": revision]) }

    /// In bytes.
    var downloadSize: Int { files.reduce(0) { $0 + $1.size } }

    /// Below the folder of the store. `Parakeet` is loaded from there.
    var modelFolder: String { (repository as NSString).lastPathComponent }

    /// ~/Library/Application Support/Wisp/ears, beside the natural voice. Each has a store of its own, so one can come after the other.
    static func standardFolder(for kind: ParakeetKind) -> URL {
        URL.applicationSupportDirectory.appending(path: kind == .english ? "Wisp/ears/english" : "Wisp/ears", directoryHint: .isDirectory)
    }
}
