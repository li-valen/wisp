import Foundation
import WispCore

/// The folder with the file of questions. Everything happens on one queue, in the order it was asked for.
///
/// A file that cannot be read is left alone, and the questions go into another one beside it.
final class DiaryFiles: Sendable {
    struct Contents: Sendable {
        let book: DiaryBook
        /// Where to write from now on.
        let file: URL
        let unreadable: Int
    }

    private static let type = "json"
    private let folder: URL
    private let queue = DispatchQueue(label: "com.valen.wisp.questions", qos: .utility)

    init(folder: URL) { self.folder = folder }

    func run<T: Sendable>(_ work: @escaping @Sendable (DiaryFiles) throws -> T, then: @escaping @MainActor @Sendable (Result<T, Error>) -> Void) {
        queue.async {
            let result = Result { try work(self) }
            DispatchQueue.main.async { then(result) }
        }
    }

    func settle() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    // MARK: On the queue

    /// There are several files if one could not be read for a while. Then they become one, or questions would lie there that nobody sees.
    func load() throws -> Contents {
        let files = try all()
        let books = files.compactMap { file in Self.book(in: file).map { (file: file, book: $0) } }
        let unreadable = files.count - books.count
        guard let first = books.first else { return Contents(book: DiaryBook(), file: freeFile(besides: files), unreadable: unreadable) }
        let rest = books.dropFirst()
        let book = rest.reduce(first.book) { $0.merged(with: $1.book) }
        if !rest.isEmpty {
            try write(book, to: first.file)
            try rest.map(\.file).forEach(delete)
        }
        return Contents(book: book, file: first.file, unreadable: unreadable)
    }

    private static func book(in file: URL) -> DiaryBook? { (try? Data(contentsOf: file)).flatMap { try? DiaryBook(json: $0) } }

    private func freeFile(besides files: [URL]) -> URL {
        let taken = Set(files.map(\.lastPathComponent))
        let names = (1...).lazy.map { "questions\($0 == 1 ? "" : " \($0)").\(Self.type)" }
        return folder.appending(path: names.first { !taken.contains($0) } ?? "questions.\(Self.type)", directoryHint: .notDirectory)
    }

    func write(_ book: DiaryBook, to file: URL) throws {
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var unbacked = URLResourceValues()
            unbacked.isExcludedFromBackup = true  // what is deleted here is deleted
            var folder = folder
            try folder.setResourceValues(unbacked)
        }
        try book.json().write(to: file, options: .atomic)
    }

    func delete(_ file: URL) throws {
        do { try FileManager.default.removeItem(at: file) } catch CocoaError.fileNoSuchFile { return }  // it is gone already
    }

    func deleteAll() throws { try all().forEach(delete) }

    private func all() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == Self.type }.sorted { $0.path < $1.path }
    }
}
