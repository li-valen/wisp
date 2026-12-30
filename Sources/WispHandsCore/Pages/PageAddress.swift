import Foundation

/// The address of a link as Claude gets it: without what signs somebody in, and short if it is on the same site.
public enum PageAddress {
    /// They lead nowhere, and what they hold can be long.
    private static let codes: Set = ["javascript", "data", "blob"]
    private static let gone = "…"
    private static let longest = 400

    /// Nil if it has none.
    static func short(_ address: String, from base: URL?) -> String? {
        guard let url = URL(string: address) else { return nil }
        if let scheme = url.scheme?.lowercased(), codes.contains(scheme) { return scheme + ":" + gone }
        guard let base, url.scheme == base.scheme, url.host() == base.host(), url.port == base.port else { return clean(address) }
        let place = url.fragment().map { "#" + $0 }
        if let place, url.path() == base.path(), url.query() == base.query() { return clean(place) }
        return clean((url.path().isEmpty ? "/" : url.path()) + (url.query().map { "?" + $0 } ?? "") + (place ?? ""))
    }

    /// Without sign-ins and keys, wherever they are: in front of the host, in the path, behind "?" and "#", and in an address inside of it.
    static func clean(_ address: String) -> String {
        var rest = address[...]
        var head = ""
        if let start = rest.range(of: "://"), !rest[..<start.lowerBound].contains(where: { "/?#%".contains($0) }) {
            let end = rest[start.upperBound...].firstIndex { "/?#".contains($0) } ?? rest.endIndex
            let host = rest[start.upperBound..<end]
            head = String(rest[..<start.upperBound] + (host.lastIndex(of: "@").map { host[host.index(after: $0)...] } ?? host))
            rest = rest[end...]
        }
        let split = rest.indices.first { sign(rest[$0...], ["?", "#"], ["%3f", "%23"]) != nil } ?? rest.endIndex
        let path = rest[..<split].split(separator: "/", omittingEmptySubsequences: false).map { looksLikeKey($0) ? gone : String($0) }
        let whole = head + path.joined(separator: "/") + values(rest[split...])
        return whole.count > longest ? whole.prefix(longest) + gone : whole
    }

    /// "?a=1&token=2" with "…" for what nobody should have. An address inside an address has its signs as "%3F" and the like.
    private static func values(_ text: Substring) -> String {
        var (out, name, part) = ("", String?.none, "")
        func put() {
            let isGone = name.map { PageSecrets.isSecret($0, part) } ?? false || looksLikeKey(part[...])
            out += isGone ? gone : part
            (name, part) = (nil, "")
        }
        var rest = text
        while !rest.isEmpty {
            if let end = sign(rest, ["?", "#", "&", ";"], ["%3f", "%23", "%26"]) {
                put()
                out += end
                rest = rest.dropFirst(end.count)
            } else if name == nil, let equal = sign(rest, ["="], ["%3d"]) {
                name = part
                out += part + equal
                part = ""
                rest = rest.dropFirst(equal.count)
            } else {
                part.append(rest.removeFirst())
            }
        }
        put()
        return out
    }

    /// The sign that the text begins with, as it stands there.
    private static func sign(_ text: Substring, _ plain: Set<Character>, _ encoded: Set<String>) -> String? {
        guard let first = text.first else { return nil }
        if plain.contains(first) { return String(first) }
        guard first == "%" else { return nil }
        let start = text.prefix(3)
        return encoded.contains(start.lowercased()) ? String(start) : nil
    }

    /// A long run of letters and digits that change places all the time. "iphone15promax2024" and names with dashes stay.
    private static func looksLikeKey(_ text: Substring) -> Bool {
        text.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }.contains { run in
            let kinds = run.utf8.map { (48...57).contains($0) ? 1 : $0 >= 97 ? 2 : 3 }
            guard kinds.count >= 20, kinds.contains(1) else { return false }
            return Double(zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count) >= Double(kinds.count) * 0.35
        }
    }

    // MARK: - Which page it is

    /// Host and path, to tell one page from another. Only letters, digits and a few signs count, because browsers write the others in
    /// different ways. `PageScript` does the same with the page that it is in.
    static func mark(of address: String) -> String {
        guard let url = URL(string: address) else { return "" }
        let host = (url.host() ?? "") + (url.port.map { ":\($0)" } ?? "")
        return plain(host + url.path())
    }

    /// Google Docs draws its pages, and what is typed goes into a field that nobody sees and that always looks empty.
    public static func drawsItsText(_ address: String) -> Bool { URL(string: address)?.host() == "docs.google.com" }

    /// All of it, also what stands behind "?" and "#", where many sites say which message or product it is. For whoever is about to do something there.
    /// `PageMoves` does the same.
    public static func wholeMark(of address: String) -> String { plain(address) }

    private static func plain(_ text: String) -> String {
        var (out, skipped) = ("", 0)
        for unit in text.utf8 {
            if skipped > 0 { skipped -= 1; continue }
            if unit == UInt8(ascii: "%") { skipped = 2; continue }
            let isPlain = (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit) || "/.-_:".utf8.contains(unit)
            if isPlain { out.unicodeScalars.append(Unicode.Scalar(unit)) }
        }
        return out
    }
}
