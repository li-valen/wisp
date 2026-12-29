import CryptoKit
import Foundation

/// Keeps the files of a model in one folder: the natural voice, or what Wisp hears with. A file only gets its final name after its size and hash were checked.
actor VoiceStore {
    /// ~/Library/Application Support/Wisp/voice
    static var standardFolder: URL { URL.applicationSupportDirectory.appending(path: "Wisp/voice", directoryHint: .isDirectory) }

    /// What this Mac fetches in all, in bytes. Files with the same content count once.
    static var downloadSize: Int {
        Dictionary(grouping: VoiceFileList.files.filter(KokoroRoute.forThisMac.needs), by: \.sha256).values.reduce(0) { $0 + $1[0].size }
    }

    private static let downloadsAtOnce = 4
    private static let hashChunk = 1 << 20

    nonisolated let folder: URL
    private let files: [VoiceFile]
    private let fileManager = FileManager.default

    init(folder: URL = VoiceStore.standardFolder, files: [VoiceFile]) {
        self.folder = folder
        self.files = files
    }

    /// Whether everything was fetched and checked before. The note holds the list it was checked against, so another
    /// version of Wisp with other files checks again.
    var isComplete: Bool {
        guard let note = try? String(contentsOf: noteURL, encoding: .utf8) else { return false }
        return note == fingerprint
    }

    /// Fetches what is missing or damaged. `onProgress` gets a share from 0 to 1, on any thread.
    func complete(from source: any VoiceDownloading, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        guard !isComplete else { return }
        try makeFolder()
        // Several model sizes share their weights, which are fetched only once.
        let groups = Dictionary(grouping: files, by: \.sha256).values.map { $0 }
        let missing = try groups.filter { try !placeCopies(of: $0) }
        let progress = DownloadProgress(total: missing.reduce(0) { $0 + $1[0].size }, onChange: onProgress)
        try await withThrowingTaskGroup(of: [VoiceFile].self) { tasks in
            var waiting = missing.sorted { $0[0].size > $1[0].size }[...]
            func startNext() {
                guard let next = waiting.popFirst() else { return }
                tasks.addTask {
                    try await self.fetch(next[0], from: source, progress: progress)
                    return next
                }
            }
            for _ in 0..<Self.downloadsAtOnce { startNext() }
            while let done = try await tasks.next() {
                guard try placeCopies(of: done) else { throw VoiceFileError.wrongContent(done[0].path) }
                startNext()
            }
        }
        if files.contains(where: \.isVoice) {
            try convertVoices()
            try writeIndexes()
        }
        try fileManager.removeItem(at: incoming)
        try Data(fingerprint.utf8).write(to: noteURL, options: .atomic)
    }

    /// Deletes what nobody reads any more, once the voice was loaded: packages, because Core ML compiled each into a bundle of
    /// its own, and models that another version of Wisp or macOS needed.
    func tidy() throws {
        for directory in ["base", "fast", "decoder", "fold", "voices"].map({ "\(VoiceFileList.modelFolder)/\($0)" }) {
            for item in try contents(of: directory) where isLeftover(item, in: directory) { try fileManager.removeItem(at: item) }
        }
        let release = (VoiceFileList.modelFolder as NSString).deletingLastPathComponent as NSString
        for other in try contents(of: release.deletingLastPathComponent) where other.lastPathComponent != release.lastPathComponent {
            try fileManager.removeItem(at: other)
        }
    }

    private func isLeftover(_ item: URL, in directory: String) -> Bool {
        guard ["mlpackage", "mlmodelc"].contains(item.pathExtension) else { return false }
        let name = item.deletingPathExtension()
        guard files.contains(where: { $0.model == "\(directory)/\(name.lastPathComponent)" }) else { return true }
        return item.pathExtension == "mlpackage" && fileManager.fileExists(atPath: "\(name.path).mlmodelc/coremldata.bin")
    }

    private func contents(of place: String) throws -> [URL] {
        let directory = folder.appending(path: place)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        return try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    /// For a voice that does not load: has everything checked again, and what Core ML made of it made again.
    func distrust() throws {
        if fileManager.fileExists(atPath: noteURL.path) { try fileManager.removeItem(at: noteURL) }
        for bundle in Set(files.compactMap(\.compiledPlace)) {
            let url = folder.appending(path: bundle)
            if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
        }
    }

    // MARK: - Files

    private var noteURL: URL { folder.appending(path: "checked") }
    private var incoming: URL { folder.appending(path: "incoming", directoryHint: .isDirectory) }
    private var fingerprint: String {
        let lines = files.map { "\($0.size) \($0.sha256) \($0.place)" }.joined(separator: "\n")
        return SHA256.hash(data: Data(lines.utf8)).hex
    }

    private func makeFolder() throws {
        try fileManager.createDirectory(at: incoming, withIntermediateDirectories: true)
        var unbacked = URLResourceValues()
        unbacked.isExcludedFromBackup = true  // it can be fetched again at any time
        var folder = folder
        try folder.setResourceValues(unbacked)
    }

    /// Puts one good copy, wherever it is, in all places that need it. Returns false if there is none.
    private func placeCopies(of same: [VoiceFile]) throws -> Bool {
        let places = same.map { folder.appending(path: $0.place) }
        let fetched = incoming.appending(path: same[0].sha256)
        guard let good = try (places + [fetched]).first(where: { try isGood($0, for: same[0]) }) else { return false }
        for place in places where place != good {
            try fileManager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: place.path) { try fileManager.removeItem(at: place) }
            try fileManager.copyItem(at: good, to: place)  // shares the storage on APFS
        }
        if fileManager.fileExists(atPath: fetched.path) { try fileManager.removeItem(at: fetched) }
        return true
    }

    private nonisolated func fetch(_ file: VoiceFile, from source: any VoiceDownloading, progress: DownloadProgress) async throws {
        let target = folder.appending(path: "incoming/\(file.sha256)")
        try await source.download(file, to: target) { progress.update(file, bytes: $0) }
        guard try isGood(target, for: file) else {
            try? FileManager.default.removeItem(at: target)
            throw VoiceFileError.wrongContent(file.path)
        }
        progress.update(file, bytes: file.size)
    }

    private nonisolated func isGood(_ url: URL, for file: VoiceFile) throws -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard try handle.seekToEnd() == file.size else { return false }
        try handle.seek(toOffset: 0)
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try handle.read(upToCount: Self.hashChunk), !data.isEmpty else { return false }
            hash.update(data: data)
            return true
        }) {}
        return hash.finalize().hex == file.sha256
    }

    // MARK: - What FluidAudio would otherwise ask the network for

    /// The voices other than the standard one come as JSON. FluidAudio reads them as plain numbers.
    private func convertVoices() throws {
        for file in files where file.path.hasPrefix("voices/") {
            let source = folder.appending(path: file.place)
            let rows = try JSONDecoder().decode([String: [Float]].self, from: Data(contentsOf: source))
            let numbers = try VoiceRows.flattened(rows, name: file.path)
            let data = numbers.withUnsafeBufferPointer { Data(buffer: $0) }  // little-endian, like every Mac
            try data.write(to: source.deletingPathExtension().appendingPathExtension("bin"), options: .atomic)
        }
    }

    /// Two lists of base files that FluidAudio takes from Hugging Face's API unless they are here.
    private func writeIndexes() throws {
        let base = files.filter { $0.place.hasPrefix("\(VoiceFileList.modelFolder)/base/") }
        let isLate = { (file: VoiceFile) in file.path.contains("KokoroVocoder_v2.") }
        for (name, entries) in [("base-index-v3", base.filter { !isLate($0) }), ("vocoder-v2-index-v3", base.filter(isLate))] {
            let data = try JSONEncoder().encode(entries.map(IndexEntry.init))
            try data.write(to: folder.appending(path: "\(VoiceFileList.modelFolder)/\(name).json"), options: .atomic)
        }
    }
}

/// Hugging Face's own form of a file listing. Naming the SHA-256 makes FluidAudio check that one.
private struct IndexEntry: Encodable {
    struct Large: Encodable { let oid: String }
    let type = "file"
    let path: String
    let size: Int
    let lfs: Large

    init(_ file: VoiceFile) { (path, size, lfs) = (file.path, file.size, Large(oid: file.sha256)) }
}

/// A voice is one row of numbers for each possible length of a sentence.
enum VoiceRows {
    static let count = 510
    static let width = 256

    static func flattened(_ rows: [String: [Float]], name: String) throws -> [Float] {
        try (1...count).flatMap { number in
            guard let row = rows[String(number)], row.count == width, row.allSatisfy(\.isFinite) else {
                throw VoiceFileError.wrongContent(name)
            }
            return row
        }
    }
}

/// Adds up what the downloads that run side by side have so far.
private final class DownloadProgress: @unchecked Sendable {
    private let total: Int
    private let onChange: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var bytes: [String: Int] = [:]

    init(total: Int, onChange: @escaping @Sendable (Double) -> Void) { (self.total, self.onChange) = (total, onChange) }

    func update(_ file: VoiceFile, bytes count: Int) {
        let sum = lock.withLock {
            bytes[file.sha256] = min(count, file.size)
            return bytes.values.reduce(0, +)
        }
        onChange(total == 0 ? 1 : Double(sum) / Double(total))
    }
}

private extension VoiceFile {
    /// The model this file belongs to, without the extension that says whether it is compiled.
    var model: String? {
        [".mlpackage/", ".mlmodelc/"].compactMap { place.range(of: $0) }.first.map { String(place[..<$0.lowerBound]) }
    }

    /// The bundle that Core ML makes from the package this file belongs to.
    var compiledPlace: String? {
        place.contains(".mlpackage/") ? model.map { "\($0).mlmodelc" } : nil
    }
}

private extension SHA256Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
