import Foundation

/// Where a server is. It has to be reached with https, unless it runs on this Mac.
public struct ServerAddress: Equatable, Sendable {
    public enum Problem: Error, LocalizedError, Equatable {
        case unreadable, notEncrypted, tooMuch

        public var errorDescription: String? {
            switch self {
            case .unreadable: "That is not an address. One looks like https://example.com/v1"
            case .notEncrypted: "Only a server on this Mac can go without https. Your screen would travel in the open."
            case .tooMuch: "Leave out names, passwords and anything after ? or #."
            }
        }
    }

    private static let loopback: Set = ["localhost", "127.0.0.1", "::1"]
    private static let usualPath = "/v1"
    private static let questionPath = "/chat/completions"
    private static let standardPorts = ["https": 443, "http": 80]

    /// Without a slash at the end.
    public let url: URL
    public let isOnThisMac: Bool
    /// The scheme, the host and the port. A key belongs to this and to nothing else.
    public let place: String

    /// Reads what somebody typed. Without a scheme it is https, or http on this Mac, and without a path it is /v1, where nearly all of these servers answer.
    public init(_ text: String) throws {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, var parts = Self.parts(of: typed), let host = Self.host(of: parts), !host.isEmpty else { throw Problem.unreadable }
        guard parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { throw Problem.tooMuch }
        isOnThisMac = Self.loopback.contains(host)
        switch parts.scheme {
        case "https": break
        case "http" where isOnThisMac: break
        case "http": throw Problem.notEncrypted
        default: throw Problem.unreadable
        }
        let (name, path) = (parts.host?.lowercased(), Self.tidied(parts.path))
        (parts.host, parts.path) = (name, path)
        guard let url = parts.url, let place = Self.place(of: url) else { throw Problem.unreadable }
        (self.url, self.place) = (url, place)
    }

    /// The host alone, for the panel: "openrouter.ai".
    public var host: String { place.components(separatedBy: "://").last ?? place }

    public func appending(_ path: String) -> URL { url.appending(path: path) }

    /// An address on the same host that is not below this one: `/api/show`.
    public func atRoot(_ path: String) -> URL? { URL(string: place + path) }

    /// Whether this is on the very same host. Nothing is sent anywhere else.
    public func covers(_ other: URL?) -> Bool { other.flatMap(Self.place) == place }

    private static func parts(of typed: String) -> URLComponents? {
        if typed.contains("://") {
            guard var parts = URLComponents(string: typed) else { return nil }
            let scheme = parts.scheme?.lowercased()
            parts.scheme = scheme
            return parts
        }
        guard let guess = URLComponents(string: "https://" + typed), let host = host(of: guess) else { return nil }
        return loopback.contains(host) ? URLComponents(string: "http://" + typed) : guess
    }

    private static func host(of parts: URLComponents) -> String? {
        parts.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    private static func tidied(_ path: String) -> String {
        var path = path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(questionPath) { path.removeLast(questionPath.count) }
        return path.isEmpty ? usualPath : path
    }

    private static func place(of url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), let scheme = parts.scheme?.lowercased(), let host = host(of: parts) else { return nil }
        let port = parts.port.flatMap { $0 == standardPorts[scheme] ? nil : ":\($0)" } ?? ""
        return "\(scheme)://\(host.contains(":") ? "[\(host)]" : host)\(port)"
    }
}
