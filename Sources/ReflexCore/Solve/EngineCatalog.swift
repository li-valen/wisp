import Foundation

/// The programs of others that Wisp may ask for moves, or suggest to get. Only these: never one that a page or an answer of Claude's names. All of them are in Homebrew's own
/// catalogue, none is part of Wisp, and each runs as a process of its own.
public struct EngineInfo: Equatable, Sendable {
    /// What a solver calls it by, and Homebrew's formula and the name of the program.
    public let id: String
    public let title: String, plays: String, source: String, license: String, size: String
}

public enum EngineCatalog {
    /// Those that speak UCI.
    public static let all = [
        EngineInfo(id: "stockfish", title: "Stockfish", plays: "chess", source: "stockfishchess.org, by Homebrew", license: "GPL 3.0", size: "about 95 MB"),
    ]

    public static func engine(_ name: String) -> EngineInfo? { all.first { $0.id == name.lowercased() } }

    /// Where Homebrew and people put programs.
    static let folders = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/local/games", NSHomeDirectory() + "/bin", NSHomeDirectory() + "/.local/bin"]

    /// - Parameter own: The path that the person has set.
    public static func path(of engine: EngineInfo, own: String? = nil, in folders: [String]? = nil) -> URL? {
        let all = [own].compactMap { $0 }.filter { $0.hasPrefix("/") } + (folders ?? Self.folders).map { $0 + "/" + engine.id }
        return all.first { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
        }.map { URL(fileURLWithPath: $0) }
    }
}
