import Foundation

/// The address of a link as Claude gets it: without what signs somebody in, and short if it is on the same site.
enum PageAddress {
    private static let ignored: Set = ["javascript", "data", "blob"]
    /// Of the name of a value behind "?" or "#".
    private static let secretParts = [
        "token", "csrf", "xsrf", "nonce", "secret", "passw", "credential", "jwt", "apikey", "api-key", "api_key", "signature", "session", "authenticity",
    ]
    private static let secretNames: Set = ["auth", "sig", "sid", "key", "pwd", "pass", "code", "state", "otp", "pin", "ticket"]
    private static let shortestKey = 8
    private static let gone = "…"
    private static let longest = 400

    /// Nil for a place in the page itself and for what leads nowhere.
    static func short(_ address: String, from base: URL?) -> String? {
        guard let url = URL(string: address), !ignored.contains(url.scheme?.lowercased() ?? "") else { return nil }
        guard let base, url.scheme == base.scheme, url.host() == base.host(), url.port == base.port else { return clean(address) }
        if url.path() == base.path(), url.query() == base.query(), url.fragment() != nil { return nil }
        let path = (url.path().isEmpty ? "/" : url.path()) + (url.query().map { "?" + $0 } ?? "") + (url.fragment().map { "#" + $0 } ?? "")
        return clean(path)
    }

    /// Without sign-ins and keys, wherever they are: in front of the host, in the path, behind "?" and "#".
    static func clean(_ address: String) -> String {
        var rest = address[...]
        var head = ""
        if let start = rest.range(of: "://") {
            let end = rest[start.upperBound...].firstIndex { "/?#".contains($0) } ?? rest.endIndex
            let host = rest[start.upperBound..<end]
            head = String(rest[..<start.upperBound] + (host.lastIndex(of: "@").map { host[host.index(after: $0)...] } ?? host))
            rest = rest[end...]
        }
        let split = rest.firstIndex { "?#".contains($0) } ?? rest.endIndex
        let path = rest[..<split].split(separator: "/", omittingEmptySubsequences: false).map { looksLikeKey($0) ? gone : String($0) }
        let whole = head + path.joined(separator: "/") + values(rest[split...])
        return whole.count > longest ? whole.prefix(longest) + gone : whole
    }

    /// "?a=1&token=2" with "…" for what nobody should have.
    private static func values(_ text: Substring) -> String {
        var (out, part) = ("", "")
        func cleaned(_ part: String) -> String {
            guard let equal = part.firstIndex(of: "=") else { return looksLikeKey(part[...]) ? gone : part }
            let (name, value) = (part[..<equal], part[part.index(after: equal)...])
            return "\(name)=" + (isSecret(name, value) || looksLikeKey(value) ? gone : String(value))
        }
        for sign in text {
            if "?#&;".contains(sign) {
                out += cleaned(part) + String(sign)
                part = ""
            } else {
                part.append(sign)
            }
        }
        return out + cleaned(part)
    }

    private static func isSecret(_ name: Substring, _ value: Substring) -> Bool {
        let name = name.lowercased()
        if secretParts.contains(where: name.contains) { return true }
        // "state=ny" is a place.
        return value.count >= shortestKey && name.split { "-_.:".contains($0) }.last.map { secretNames.contains(String($0)) } ?? false
    }

    /// A long run of letters and digits that change places all the time. "iphone15promax2024" and names with dashes stay.
    private static func looksLikeKey(_ text: Substring) -> Bool {
        text.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }.contains { run in
            let kinds = run.utf8.map { (48...57).contains($0) ? 1 : $0 >= 97 ? 2 : 3 }
            guard kinds.count >= 20, kinds.contains(1) else { return false }
            return Double(zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count) >= Double(kinds.count) * 0.35
        }
    }
}
