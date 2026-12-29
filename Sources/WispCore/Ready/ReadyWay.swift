import Foundation

/// A page that always answers the same kind of question: the map for "how far is Bergen", the forecast for "will it rain tonight". Wisp opens it the moment the
/// sentence is clear, while Claude is still thinking. It only opens a page, so nothing is lost if they meant something else.
///
/// English only, whole sentences only, and only what cannot well mean anything else: everything that is not here goes to Claude alone, which finds its own way.
/// A new kind is a row in `ReadyWays.table`, and perhaps a service.
public struct ReadyWay: Equatable, Sendable {
    /// Which page it is. The raw value is the name of the setting for another one.
    public enum Service: String, CaseIterable, Sendable {
        case route, weather, near, search, video

        /// "{}" is where the words go.
        public var standard: String {
            switch self {
            case .route: "https://www.google.com/maps/dir/?api=1&destination={}"  // without a start it is where they are
            case .weather, .search: "https://www.google.com/search?q={}"
            case .near: "https://www.google.com/maps/search/{}"
            case .video: "https://www.youtube.com/results?search_query={}"
            }
        }

        /// `defaults write com.valen.wisp way.route "https://maps.apple.com/?daddr={}"` takes Apple's map, and "off" none at all.
        public var setting: String { "way.\(rawValue)" }
    }

    public let service: Service
    /// What is looked for there.
    public let words: String
    /// How they want to get there, as Google's addresses call it.
    public var mode: String?

    public init(_ service: Service, _ words: String, mode: String? = nil) { (self.service, self.words, self.mode) = (service, words, mode) }

    /// Nil if they want none of this kind.
    /// - Parameter setting: What they have put in place of the usual page. One without a place for the words does not count.
    public func address(_ setting: (Service) -> String? = { _ in nil }) -> String? {
        let chosen = setting(service), own = chosen.flatMap { $0.contains("{}") ? $0 : nil }
        guard chosen != "off" else { return nil }
        let address = (own ?? service.standard).replacingOccurrences(of: "{}", with: Self.escaped(words))
        return own == nil ? address + (mode.map { "&travelmode=\($0)" } ?? "") : address
    }

    /// What Claude is told. It gets the question at the same moment, and decides whether that is the page that they want.
    public func note(_ address: String) -> String {
        """
        <app_note>Wisp is getting this page ready for it, behind their window: \(address)
        If it answers them, say your one short sentence and open that very address, which shows it at once. Otherwise leave it, and don't mention it.\
        \(service == .route ? " If the map has no start then, choose their location there." : "")</app_note>
        """
    }

    /// Whether a window with this title may show the answer already. Then it stays as it is.
    public func isPerhaps(in title: String) -> Bool {
        let there = Set(title.spokenWords), own = words.spokenWords.filter { $0.count > 2 }
        return own.contains(where: there.contains) || service == .route && there.contains("maps")
    }

    private static func escaped(_ words: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~ ")
        return (words.addingPercentEncoding(withAllowedCharacters: plain) ?? "").replacingOccurrences(of: " ", with: "+")
    }
}
