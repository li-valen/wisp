import Foundation
import WispVisuals

/// What is seen in space, in one word:
///
///     space:u(1,2,1)v(0,1,2)span(u,v)            two vectors and the plane of all their sums
///     space:[1,0,0;0,1,0;0,0,0]b(1,2,2)          what a matrix does to space, and to b. Its rows end with a semicolon
///
/// Numbers may be written as formulas without names, such as `1/3` or `cos(pi/6)`.
struct SpaceWord: Equatable, Sendable {
    struct Vector: Equatable, Sendable {
        /// "" for one without a name.
        let name: String
        let tip: Place3
    }

    static let start = "space"
    private static let mostVectors = 6
    private static let farthest = 1000.0

    let map: SpaceMap?
    let vectors: [Vector]
    /// The numbers of the vectors that span each of them.
    let spans: [[Int]]

    /// Nil for every other word, and for one that is not right.
    init?(_ word: String) {
        guard word.hasPrefix(Self.start) else { return nil }
        var rest = word.dropFirst(Self.start.count).drop { $0 == ":" }
        var (map, vectors, names): (SpaceMap?, [Vector], [[String]]) = (nil, [], [])
        while let first = rest.first {
            if first == ";" || first == "," { rest = rest.dropFirst(); continue }
            if first == "[" {
                guard map == nil, let end = rest.firstIndex(of: "]"), let read = Self.map(rest[rest.index(after: rest.startIndex) ..< end]) else { return nil }
                (map, rest) = (read, rest[rest.index(after: end)...])
                continue
            }
            let name = String(rest.prefix { $0.isLetter || $0.isNumber })
            guard let inside = Self.brackets(&rest, after: name) else { return nil }
            if name == "span" { names.append(Self.split(inside, at: ",")); continue }
            guard let tip = Self.place(inside), vectors.count < Self.mostVectors else { return nil }
            vectors.append(Vector(name: name, tip: tip))
        }
        let spans = names.map { $0.compactMap { name in vectors.firstIndex { $0.name == name } } }
        guard map != nil || !vectors.isEmpty, zip(spans, names).allSatisfy({ $0.count == $1.count && !$0.isEmpty }) else { return nil }
        (self.map, self.vectors, self.spans) = (map, vectors, spans)
    }

    /// What stands in the brackets that follow a name. Nil when none do, or when they do not close.
    private static func brackets(_ rest: inout Substring, after name: String) -> Substring? {
        let start = rest.index(rest.startIndex, offsetBy: name.count)
        guard start < rest.endIndex, rest[start] == "(" else { return nil }
        var depth = 0
        for index in rest[start...].indices {
            depth += rest[index] == "(" ? 1 : rest[index] == ")" ? -1 : 0
            guard depth == 0 else { continue }
            defer { rest = rest[rest.index(after: index)...] }
            return rest[rest.index(after: start) ..< index]
        }
        return nil
    }

    private static func split(_ text: Substring, at mark: Character) -> [String] {
        var (parts, depth) = ([""], 0)
        for letter in text {
            depth += letter == "(" ? 1 : letter == ")" ? -1 : 0
            if letter == mark, depth == 0 { parts.append("") } else { parts[parts.count - 1].append(letter) }
        }
        return parts
    }

    private static func place(_ text: Substring) -> Place3? {
        let words = split(text, at: ",")
        // A word that is no formula has no value either, and then the whole stamp is left to others.
        let numbers = words.compactMap { (try? Formula($0))?.constant }.filter { abs($0) <= farthest }
        return numbers.count == 3 && words.count == 3 ? Place3(numbers[0], numbers[1], numbers[2]) : nil
    }

    /// Two rows are a map onto the floor.
    private static func map(_ text: Substring) -> SpaceMap? {
        let words = split(text, at: ";")
        let rows = words.compactMap { place($0[...]) }
        guard rows.count == words.count, (2 ... 3).contains(rows.count) else { return nil }
        return SpaceMap(rows: (rows + (rows.count == 2 ? [.zero] : [])).map { [$0.x, $0.y, $0.z] })
    }
}
