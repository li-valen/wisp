import Foundation
import WispCore

/// Reads whether a sentence asks for something that changes the Mac itself: "restart my Mac", "update everything and then shut it down", "run it with
/// sudo". When in doubt it says no, and Wisp asks one question.
struct AskedWords {
    /// Each sentence, cut where another wish can begin. Questions such as "how do I restart my Mac?" ask for nothing.
    private let parts: [String]
    private let all: String

    init(_ words: String) { self.init(Self.sentences(in: Self.plain(words)).filter { !Self.question.matches($0) }) }

    /// What Claude has offered to do: "Shall I restart your Mac now?"
    init(offer answer: String) {
        let question = Self.plain(answer).split(separator: "?", omittingEmptySubsequences: false).dropLast().last.map(String.init) ?? ""
        let last = Self.sentences(in: question).last ?? ""
        self.init([Self.offering.replacing(in: last, with: "")])
    }

    /// What Claude has explained: "Open the Apple menu and choose Restart."
    init(shown answer: String) { self.init(Self.sentences(in: Self.plain(answer))) }

    private init(_ sentences: [String]) {
        parts = sentences.flatMap { Self.joining.replacing(in: $0, with: "\n").split(separator: "\n").map(Self.trimmed) }.filter { !$0.isEmpty }
        all = sentences.joined(separator: " ")
    }

    /// Whether it only agrees to what was said before.
    static func isOnlyYes(_ words: String) -> Bool {
        yes.matches(plain(words).split { !$0.isLetter && !$0.isNumber }.joined(separator: " "))
    }

    /// - Parameter earlier: What "it" can be about as well.
    func ask(for change: MacChange, about thing: String, after earlier: [AskedWords] = []) -> Bool {
        let isAboutMac = { ([self] + earlier).contains { Self.mac.matches($0.all) } }
        switch change {
        case .restart: return hasOrder(Self.restart) || (hasOrder(Self.restartIt) || Self.offAndOn.matches(all)) && isAboutMac()
        case .shutDown: return hasOrder(Self.shutDown) || hasOrder(Self.shutItDown) && isAboutMac()
        case .logOut: return hasOrder(Self.logOut)
        case .administrator: return Self.administrator.matches(all)
        case .script: return Self.script.matches(all) || Self.installing.matches(all) && names(oneOf: Self.pieces(ofAddress: thing))
        case .access: return Self.permission.matches(all) || names(oneOf: thing.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
    }

    // MARK: - Pieces

    private func hasOrder(_ order: WordPattern) -> Bool {
        parts.contains { !Self.negation.matches($0) && !Self.dictation.matches($0) && order.matches($0) }
    }

    /// "Install Homebrew" asks for the script that comes from there.
    private func names(oneOf pieces: [String]) -> Bool {
        let said = all.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // "Oh my zsh" is one word in its address.
        let (joined, words) = (said.joined(), said.filter { $0.count > 1 && !Self.anywhere.contains($0) })
        return pieces.contains { piece in
            guard piece.count > 1, !Self.anywhere.contains(piece) else { return false }
            return words.contains { $0 == piece || $0.count > 3 && piece.contains($0) } || piece.count > 4 && joined.contains(piece)
        }
    }

    private static func pieces(ofAddress line: String) -> [String] {
        line.lowercased().split(whereSeparator: \.isWhitespace).filter { $0.contains(".") || $0.contains("/") }
            .flatMap { $0.split { !$0.isLetter && !$0.isNumber } }.map(String.init)
    }

    /// In every address, or in every wish.
    private static let anywhere: Set<String> = [
        "http", "https", "www", "com", "org", "net", "io", "dev", "sh", "raw", "githubusercontent", "github", "install", "installer", "script", "main", "master", "head", "latest",
        "get", "bin", "bash", "zsh", "curl", "wget", "setup", "the", "and", "my", "me", "for", "on", "in", "it", "to", "please", "mac", "app", "us", "download", "from", "with",
    ]

    /// Lowercase, without accents and quoted parts, with "dont" for "don't".
    private static func plain(_ words: String) -> String {
        let folded = quoted.replacing(in: words, with: " ").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(folded.filter { !"'’`".contains($0) }.map { $0.isLetter || $0.isNumber || ".?!;:,\n".contains($0) ? $0 : " " })
    }

    private static func sentences(in text: String) -> [String] {
        ends.replacing(in: text, with: "\n").split(separator: "\n").map(trimmed).filter { !$0.isEmpty }
    }

    private static func trimmed(_ text: Substring) -> String { text.split(separator: " ").joined(separator: " ") }
}
