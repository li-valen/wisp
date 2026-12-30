import Foundation

/// The number of a version, "0.10.0" or "v0.10.0", counted part by part: 0.10 comes after 0.9.
public struct ReleaseNumber: Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]
    private static let mostParts = 4, longestPart = 6

    /// Nil for everything else, such as "1.0-beta": only whole versions are offered.
    public init?(_ text: String) {
        let pieces = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { $0.count <= Self.longestPart && $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
        guard (1...Self.mostParts).contains(pieces.count), numbers.count == pieces.count else { return nil }
        parts = numbers
    }

    /// From what GitHub says about the newest version. Only the number is taken from it, never an address or a text.
    public init?(reply: Data) {
        struct Reply: Decodable { let tag_name: String, draft: Bool?, prerelease: Bool? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: reply), reply.draft != true, reply.prerelease != true else { return nil }
        self.init(reply.tag_name)
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    private var counted: [Int] { parts + [Int](repeating: 0, count: Self.mostParts - parts.count) }
    public static func == (one: ReleaseNumber, other: ReleaseNumber) -> Bool { one.counted == other.counted }
    public static func < (one: ReleaseNumber, other: ReleaseNumber) -> Bool { one.counted.lexicographicallyPrecedes(other.counted) }
}
