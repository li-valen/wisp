import Foundation

/// An address that changes something as soon as somebody follows it, puts a program on the Mac, or does not say where it leads.
///
/// It is told by its words alone, so one that says nothing of the kind is followed.
enum ActingLink {
    static func acts(_ address: String) -> Bool {
        let plain = address.removingPercentEncoding ?? address
        guard let (host, rest) = split(plain) else { return true }  // a call, a mail, a script or another app
        if places.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return true }
        // What it goes on to is all that matters of a redirect.
        let next = rest.range(of: "https?://", options: [.regularExpression, .caseInsensitive]).map { String(rest[$0.lowerBound...]) }
        if let next, acts(next) { return true }
        let own = spaced(next.map { String(rest.dropLast($0.count)) } ?? rest), parts = own.split { "/?&=#".contains($0) }.map { RiskText(String($0)) }
        let isProgram = rest.lowercased().split { "/?&=#".contains($0) }.contains { part in programs.contains(where: part.hasSuffix) }
        return isProgram || !doing.isDisjoint(with: RiskText(own).words) || RiskText(own).hasPhrase(of: leaving)
            || parts.contains { $0.count <= longestName && $0.firstWord.map(names.contains) ?? false || $0.count == 1 && $0.firstWord.map { switches.contains($0) || whole.contains($0) } ?? false }
            || next == nil && parts.contains { $0.count == 1 && $0.firstWord.map(onwards.contains) ?? false }
    }

    /// Host and the rest, both empty for the part of one that stands on a page: "/visit/hours". Nil if it leads to no page.
    private static func split(_ address: String) -> (host: String, rest: String)? {
        guard let scheme = address.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) else { return ("", address) }
        guard ["http:", "https:"].contains(address[scheme].lowercased()) else { return nil }
        let whole = address[scheme.upperBound...].drop { $0 == "/" }, host = whole.prefix { !"/?#".contains($0) }
        return (host.lowercased(), String(whole.dropFirst(host.count)))
    }

    /// "cancelOrder" is two words.
    private static func spaced(_ text: String) -> String { text.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression) }

    private static func list(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }

    private static let programs = [
        ".dmg", ".pkg", ".mpkg", ".zip", ".gz", ".tgz", ".xip", ".app", ".jar", ".iso", ".command", ".terminal", ".sh", ".exe", ".msi", ".mobileconfig",
        ".7z", ".rar", ".scpt", ".shortcut", ".workflow", ".inetloc", ".webloc", ".docm", ".xlsm",
    ]
    /// Anywhere in an address, where "order" sorts a list and "post" is a page of a diary.
    static let doing = list("""
    pay buy checkout cart basket purchase subscribe unsubscribe donate send submit delete remove cancel confirm accept approve vote upvote logout signout renew transfer
    add addtocart install authorize oauth redeem claim activate
    unsub optout rsvp respond deactivate disable enable revoke withdraw enroll reorder download signoff logoff
    """)
    static let leaving = ["log out", "sign out", "log off", "sign off", "opt out", "order place", "place order", "form response"].map { RiskText($0) }
    /// As the name of a part of it: "/verify-email", but not "/how-they-follow-the-storm".
    private static let names = list("verify follow unfollow execute join invite reset block unblock mute unmute report publish unlock")
    private static let longestName = 2
    /// The same if it is all of that part: "/payment?a=50", but not "/payment-methods".
    private static let whole = list("confirmation deletion bid apply reboot invitation invitations payment")
    /// "?notifications=off"
    private static let switches = list("on off")
    /// It leads somewhere else and does not say where.
    private static let onwards = list("redirect redir goto outbound")
    /// Where every link is a call that begins, or leads somewhere that nobody can tell.
    private static let places = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com",
        "bit.ly", "t.co", "tinyurl.com", "goo.gl", "ow.ly", "is.gd", "buff.ly", "lnkd.in", "cutt.ly", "rb.gy", "tiny.cc", "rebrand.ly", "shorturl.at", "forms.gle",
    ]
}
