// The address checks are reduced from Freefall's OpenTarget.swift (MIT, see THIRD_PARTY.md).
import Foundation

/// What an "@do open" line asks for. Only its text is read here, so whether a folder or an app exists is not known yet.
public enum OpenRequest: Equatable, Sendable {
    /// A web or mail address, or a page of the System Settings.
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

    /// The web address that a name like "github.com" stands for. Nil for other names. Some apps are called like this too, such
    /// as zoom.us, so look for one first.
    public static func site(named name: String) throws -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.contains(where: \.isWhitespace), let host = name.split(whereSeparator: { "/?#".contains($0) }).first else {
            return nil
        }
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, let ending = labels.last, siteEndings.contains(String(ending)),
              labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) else { return nil }
        return try link("https://" + name)
    }

    /// Not every ending there is: "com.apple.Notes" and "Node.js" are no sites.
    private static let siteEndings: Set<String> = [
        "com", "org", "net", "edu", "gov", "io", "ai", "dev", "co", "me", "info", "tv", "us", "ca", "uk", "ie", "au", "nz", "de",
        "at", "ch", "fr", "be", "nl", "es", "pt", "it", "eu", "se", "no", "dk", "fi", "pl", "cn", "hk", "tw", "jp", "kr", "in",
        "br", "mx",
    ]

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
        guard text.count <= LineLimits.urlCharacters, text.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, isAllowed(parts) || isSettingsPage(text) else { throw HandsFailure.refusedAddress }
        return url
    }

    /// Such as "x-apple.systempreferences:com.apple.Sound-Settings.extension", with one word behind "?" for a part of it. It only shows the page.
    private static func isSettingsPage(_ text: String) -> Bool {
        text.range(of: "^x-apple\\.systempreferences:[a-z0-9.-]+(?:\\?[a-z0-9_-]+)?$", options: [.regularExpression, .caseInsensitive]) != nil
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

extension HandCommand {
    /// Whether it brings up an app, and not a page or a folder. What is refused brings up nothing.
    public var opensApp: Bool {
        switch self {
        case .focus: return true
        case let .open(text):
            switch try? OpenRequest.reading(text) {
            case let .app(name)?: return (try? OpenRequest.site(named: name)) == nil
            case let .link(url)?: return url.scheme?.lowercased() == "x-apple.systempreferences"
            case .folder?, nil: return false
            }
        case .click, .type, .key, .scroll, .drag, .menu, .wait, .done: return false
        }
    }
}
