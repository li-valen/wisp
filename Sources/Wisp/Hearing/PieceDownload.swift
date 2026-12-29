import Foundation

/// Fetches a large file piece by piece, so that a break costs one piece and not all of it. `VoiceStore` checks the whole.
struct PieceDownload: VoiceDownloading {
    /// 64 MB: a few seconds of a home connection.
    static let standardPiece = 64 << 20

    let source: HuggingFace
    var piece = Self.standardPiece

    func download(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        guard file.size > piece else { return try await source.download(file, to: target, onBytes: onBytes) }
        let part = target.appendingPathExtension("part"), next = target.appendingPathExtension("piece")
        var done = try Self.size(of: part)
        if done > file.size { (done, _) = (0, try FileManager.default.removeItem(at: part)) }
        while done < file.size {
            try Task.checkCancellation()
            let begin = done, end = min(begin + piece, file.size)
            try await source.download(file, bytes: begin..<end, to: next) { onBytes(begin + $0) }
            let size = try Self.size(of: next)
            // Without parts the server sends everything.
            if size == file.size { return try Self.put(next, at: target) }
            guard size == end - begin else { throw VoiceFileError.wrongContent(file.path) }
            try Self.append(next, to: part)
            done = end
        }
        try Self.put(part, at: target)
        onBytes(file.size)
    }

    private static func size(of file: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: file.path) else { return 0 }
        return try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
    }

    private static func append(_ piece: URL, to part: URL) throws {
        if !FileManager.default.fileExists(atPath: part.path) { return try FileManager.default.moveItem(at: piece, to: part) }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }  // everything was written by then, or it has thrown
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(contentsOf: piece, options: .mappedIfSafe))
        try FileManager.default.removeItem(at: piece)
    }

    private static func put(_ file: URL, at target: URL) throws {
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: file, to: target)
    }
}
