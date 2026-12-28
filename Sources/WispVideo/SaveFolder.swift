import Foundation

/// Why something was not saved, in a sentence for the user.
public enum SaveProblem: LocalizedError, Equatable {
    case nothingMoves, noPicture, noVoice(String), noFolder(String), notSaved(String), otherStyle

    public var errorDescription: String? {
        switch self {
        case .nothingMoves: return "Nothing on this board moves, so there is no video of it."
        case .noPicture: return "The picture could not be made."
        case let .noVoice(reason): return "The voice could not be recorded. \(reason)"
        case let .noFolder(reason): return "The folder cannot be used. \(reason)"
        case let .notSaved(reason): return "Not saved. \(reason)"
        case .otherStyle: return "Wisp makes its videos in its own ink only."
        }
    }
}

/// Where pictures and films go. A file only appears there once it is whole, and never takes the place of another one.
public struct SaveFolder: Sendable {
    /// The name for a title and a type such as "mp4". The number tells files of the same name apart, from 2 on.
    public typealias Name = @Sendable (_ title: String, _ type: String, _ number: Int) -> String

    private static let mostNumbers = 10_000
    private static let longestTitle = 80
    private static let mostBytes = 200

    public let url: URL
    private let name: Name

    /// In the app, `name` is `ShelfFile.name`, so that a film stands next to the picture of its board.
    public init(_ url: URL, name: @escaping Name = { SaveFolder.name($0, $1, $2, on: Date()) }) { (self.url, self.name) = (url, name) }

    @discardableResult
    func save(_ data: Data, title: String, type: String) throws -> URL {
        try make()
        return try place(title, type) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    /// Moves a finished file into the folder.
    func take(_ file: URL, title: String, type: String) throws -> URL {
        try make()
        return try place(title, type) { try FileManager.default.moveItem(at: file, to: $0) }
    }

    /// A folder of its own on the same disk for a file that is still being written.
    func workshop() throws -> URL {
        try make()
        do {
            return try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        } catch {
            throw SaveProblem.noFolder(error.localizedDescription)
        }
    }

    private func make() throws {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw SaveProblem.noFolder(error.localizedDescription)
        }
    }

    private func place(_ title: String, _ type: String, _ put: (URL) throws -> Void) throws -> URL {
        for number in 1 ... Self.mostNumbers {
            let file = url.appending(path: name(title, type, number), directoryHint: .notDirectory)
            do {
                try put(file)
                return file
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                throw SaveProblem.notSaved(error.localizedDescription)
            }
        }
        throw SaveProblem.notSaved("There are too many files with this name.")
    }

    /// The day and the title, such as "2026-12-27 A shear.mp4".
    public static func name(_ title: String, _ type: String, _ number: Int, on date: Date) -> String {
        let day = date.formatted(.iso8601.year().month().day().dateSeparator(.dash).timeZone(separator: .omitted)).prefix(10)
        let words = title.split { $0.isWhitespace || $0.isNewline || "/\\:*?\"<>|".contains($0) }.joined(separator: " ")
        var short = String(words.prefix(longestTitle))
        while short.utf8.count > mostBytes { short.removeLast() }
        let name = short.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return "\(day) \(name.isEmpty ? "Board" : name)\(number > 1 ? " \(number)" : "").\(type)"
    }
}
