import Foundation

extension EarFileList {
    /// The list is part of the program, so a line that cannot be read is a mistake in it. The self-test reads it, too.
    static let files: [VoiceFile] = {
        do { return try parse() } catch { preconditionFailure(error.localizedDescription) }
    }()

    static func parse() throws -> [VoiceFile] { try VoiceFile.list(text, of: repository, revisions: ["r": revision]) }

    /// In bytes.
    static let downloadSize = files.reduce(0) { $0 + $1.size }

    /// Below the folder of the store. `Parakeet` is loaded from there.
    static let modelFolder = (repository as NSString).lastPathComponent

    /// ~/Library/Application Support/Wisp/ears, beside the natural voice.
    static var standardFolder: URL { URL.applicationSupportDirectory.appending(path: "Wisp/ears", directoryHint: .isDirectory) }
}
