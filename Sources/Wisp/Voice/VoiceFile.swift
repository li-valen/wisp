import Foundation

/// One file of a model that Wisp fetches: what it must be, where it comes from and where FluidAudio looks for it.
struct VoiceFile: Equatable, Sendable {
    let size: Int
    let sha256: String
    let revision: String
    /// The path in the Hugging Face repository.
    let path: String
    var repository = VoiceFileList.repository

    /// Always the official repository, at a fixed commit.
    var address: URL {
        get throws {
            let text = "https://huggingface.co/\(repository)/resolve/\(revision)/\(path)"
            guard let url = URL(string: text) else { throw VoiceFileError.badList(path) }
            return url
        }
    }

    var isVoice: Bool { repository == VoiceFileList.repository }

    /// The place below the folder of the store. FluidAudio 0.18.8 looks for the voice there and nowhere else. What is not the voice lies as it does in
    /// its repository, in a folder with that name.
    var place: String {
        guard isVoice else { return "\((repository as NSString).lastPathComponent)/\(path)" }
        let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return "kokoro/\(path)" }  // the pronunciation files at the top
        switch parts[0] {
        case "ANE-v3": return "\(VoiceFileList.modelFolder)/\(parts[1])"
        case "voices": return "\(VoiceFileList.modelFolder)/\(path)"
        case "ANE" where parts[1] == "vocab.json": return "\(VoiceFileList.modelFolder)/\(parts[1])"
        case "ANE" where parts[1].hasSuffix(".bin") && !parts[1].contains("/"): return "\(VoiceFileList.modelFolder)/voices/\(parts[1])"
        case "ANE": return "\(VoiceFileList.modelFolder)/base/\(parts[1])"
        default: return "kokoro/\(path)"
        }
    }
}

enum VoiceFileError: Error, LocalizedError, Equatable {
    case badList(String)
    case wrongContent(String)
    case badReply(Int)
    case unknownHost

    var errorDescription: String? {
        switch self {
        case .badList(let line): return "The list of files is damaged at \"\(line)\"."
        case .wrongContent(let path): return "\(path) is not the file it should be, so it was thrown away."
        case .badReply(let status): return "Hugging Face answered with an error (\(status))."
        case .unknownHost: return "Hugging Face pointed to an address that Wisp does not know."
        }
    }
}

extension VoiceFileList {
    static let modelFolder = "kokoro-82m-coreml/ANE-v3/\(release)/en"

    /// The list is part of the program, so a line that cannot be read is a mistake in it. The self-test reads it, too.
    static let files: [VoiceFile] = {
        do { return try parse(text) } catch { preconditionFailure(error.localizedDescription) }
    }()

    static func parse(_ text: String) throws -> [VoiceFile] { try VoiceFile.list(text, of: repository, revisions: revisions) }
}

extension VoiceFile {
    /// Reads one file from each line: size in bytes, SHA-256, letter of the revision, path in the repository.
    static func list(_ text: String, of repository: String, revisions: [Substring: String]) throws -> [VoiceFile] {
        try text.split(separator: "\n").map { line in
            let parts = line.split(separator: " ", maxSplits: 3)
            guard parts.count == 4, let size = Int(parts[0]), size > 0, parts[1].count == 64, let revision = revisions[parts[2]],
                  parts[3].split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !["", ".", ".."].contains($0) })
            else { throw VoiceFileError.badList(String(line)) }
            return VoiceFile(size: size, sha256: String(parts[1]), revision: revision, path: String(parts[3]), repository: repository)
        }
    }
}
