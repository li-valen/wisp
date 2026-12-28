import Foundation

/// The words that a script or an app could be called by: "install Homebrew" asks for the script that comes from there.
struct AskedNames {
    private let words: [String]
    /// "Oh my zsh" is one word in its address.
    private let joined: String

    init(_ text: String) {
        let said = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        (words, joined) = (said.filter { $0.count > 1 && !Self.anywhere.contains($0) }, said.joined())
    }

    func hasOne(of pieces: [String]) -> Bool {
        pieces.contains { piece in words.contains { $0 == piece || $0.count > 3 && piece.contains($0) } || piece.count > 4 && joined.contains(piece) }
    }

    static func pieces(of name: String) -> [String] {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 && !anywhere.contains($0) }
    }

    /// Of all the addresses in a command.
    static func pieces(ofAddress command: String) -> [String] {
        command.split(whereSeparator: \.isWhitespace).filter { $0.contains(".") || $0.contains("/") }.flatMap { pieces(of: String($0)) }
    }

    /// In every address, or in every wish.
    private static let anywhere: Set<String> = [
        "http", "https", "www", "com", "org", "net", "io", "dev", "sh", "raw", "githubusercontent", "github", "install", "installer", "script", "scripts", "main", "master", "head", "latest", "stable", "release",
        "releases", "refs", "heads",
        "tools", "tool", "home", "user", "users", "file", "files", "data", "app", "apps", "tmp", "usr", "local", "get", "bin", "bash", "zsh", "curl", "wget", "setup", "the", "and", "my",
        "me", "for", "on", "in", "it",
        "to", "please", "mac", "us", "download", "downloads", "from", "with", "example", "update", "code", "page", "site",
    ]
}

/// The addresses in a command, without "https://". If one has that in front, only such: "a.sh" may be a file as well.
enum WebHosts {
    private static let address = pattern("https?://(?:www\\.)?([^\\s\"'|;)>]+)"), bare = pattern("(?:^|\\s)((?:[a-z0-9-]+\\.)+[a-z]{2,}(?:/[^\\s\"'|;)>]*)?)")

    static func addresses(in command: String) -> Set<String> {
        let line = command.lowercased()
        let full = found(address, in: line)
        return Set(full.isEmpty ? found(bare, in: line) : full)
    }

    static func all(in command: String) -> Set<String> { Set(addresses(in: command).compactMap { $0.split(separator: "/").first.map(String.init) }) }

    private static func found(_ pattern: NSRegularExpression, in text: String) -> [String] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
    }

    private static func pattern(_ text: String) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: text) } catch { preconditionFailure("Not a pattern: \(text)") }
    }
}
