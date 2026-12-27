// The address checks are reduced from Freefall's OpenTarget.swift (MIT, see THIRD_PARTY.md).
import Foundation

/// What an "@do open" line asks for. Only its text is read here, so whether a folder or an app exists is not known yet.
public enum OpenRequest: Equatable, Sendable {
    /// A web or mail address.
    case link(URL)
    /// A path that starts with "/" or "~".
    case folder(String)
    case app(String)

    /// Throws `HandsFailure.refusedAddress` for an address of another kind, so that it is not looked up as an app.
    public static func reading(_ text: String) throws -> OpenRequest {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw HandsFailure.noSuchApp }
        if name.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil { return .link(try link(name)) }
        if name.hasPrefix("/") || name.hasPrefix("~") { return .folder(name) }
        return folder(named: name.lowercased()).map(OpenRequest.folder) ?? .app(name)
    }

    /// Music and Home are apps as well, and more likely meant, so those folders need the word "folder".
    private static func folder(named name: String) -> String? {
        let ending = " folder"
        guard name.hasSuffix(ending) else { return folders[name] }
        let bare = String(name.dropLast(ending.count))
        return folders[bare] ?? ["home": "~", "music": "~/Music"][bare]
    }

    private static let folders = [
        "desktop": "~/Desktop", "documents": "~/Documents", "downloads": "~/Downloads", "pictures": "~/Pictures",
        "movies": "~/Movies", "applications": "/Applications",
    ]

    private static func link(_ text: String) throws -> URL {
        // Browsers read "\" as "/", so with it the host would not be the one checked here.
        guard text.count <= LineLimits.urlCharacters, !text.contains("\\"),
              text.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, isAllowed(parts) else { throw HandsFailure.refusedAddress }
        return url
    }

    private static func isAllowed(_ parts: URLComponents) -> Bool {
        switch parts.scheme?.lowercased() {
        case "http", "https":
            guard let host = parts.percentEncodedHost else { return false }
            return !host.isEmpty && !host.contains("%")
        case "mailto":
            // Some mail apps also take "attach", which would put a file into the draft.
            return parts.host == nil && (parts.queryItems ?? []).allSatisfy {
                ["to", "cc", "subject", "body"].contains($0.name.lowercased())
            }
        default: return false
        }
    }
}
