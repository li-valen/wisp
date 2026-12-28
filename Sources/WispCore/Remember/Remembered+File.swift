import Foundation

/// The file that it is kept in. Plain enough to be read and changed by hand.
public extension Remembered {
    enum Unreadable: Error, Equatable { case version(Int) }

    private static let version = 1

    /// The version comes first, so that a later Wisp can change everything else.
    private struct Version: Decodable { let version: Int }

    private struct File: Codable {
        struct App: Codable {
            let name: String
            let bundleID: String
            /// Not there when the person says it as macOS does.
            let said: String?
            let notes: [String]
        }

        let version: Int
        let facts: [String]
        let apps: [App]
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let apps = apps.map { File.App(name: $0.app.name, bundleID: $0.app.bundleID, said: $0.app.said.isEmpty ? nil : $0.app.said, notes: $0.notes) }
        return try encoder.encode(File(version: Self.version, facts: facts, apps: apps))
    }

    /// Throws for a file that is damaged, or that a later Wisp wrote. What is longer than Wisp would keep stays, because it was put there on purpose.
    init(json: Data) throws {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Version.self, from: json).version
        guard version == Self.version else { throw Unreadable.version(version) }
        let file = try decoder.decode(File.self, from: json)
        self.init(
            facts: Self.lines(file.facts),
            apps: file.apps.map { app in
                let known = KnownApp(name: Self.line(app.name), bundleID: Self.line(app.bundleID), said: Self.line(app.said ?? ""))
                return AppNotes(app: known, notes: Self.lines(app.notes))
            }.filter { !$0.notes.isEmpty && !$0.app.name.isEmpty }
        )
    }

    private static func lines(_ texts: [String]) -> [String] {
        texts.map(line).reduce(into: []) { lines, line in if !line.isEmpty, !lines.contains(line) { lines += [line] } }
    }

    /// Nothing in it can look like another line of the instructions.
    private static func line(_ text: String) -> String {
        let shown = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        return shown.split { $0.isWhitespace || $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } }.joined(separator: " ")
    }
}
