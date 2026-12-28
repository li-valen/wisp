import Foundation

/// What Wisp says about its memory. It says back what it has understood, because a misheard word would otherwise stay for good.
public enum RememberReply {
    public static let forgottenAll = "Okay, I forgot all of it."
    /// The person's own list of questions is a thing of its own.
    public static let forgottenButQuestions = "Okay, I forgot all of it. Your list of questions is still there."
    public static let broughtBack = "Okay, it's back."
    public static let whichOne = "I'm not sure which one you mean. Here's the list, take your pick."
    public static let whichApp = "I can't tell which app you mean. Say its name."
    static let nothing = "Nothing yet. Say “remember that I use Arc”, and I'll keep it."

    /// "Okay, you use Arc."
    public static func kept(_ text: String, in app: String?) -> String {
        if app == nil, let name = name(in: text) { return "Okay, \(name)." }
        let place = app.map { "in \($0) " } ?? ""
        guard text.count <= longestEcho, let echo = SaidBack(text) else { return "Okay, I'll remember that\(app.map { " for \($0)" } ?? "")." }
        return "Okay, \(place)\(echo.promise)."
    }

    /// A few things are read out. More than that are only looked at.
    public static func list(_ kept: Remembered) -> String {
        let places = kept.places
        guard !places.isEmpty else { return nothing }
        guard places.count <= mostReadOut else { return "\(inWords(places.count)) things. Here they are." }
        return places.map { place in
            let words = (SaidBack(place.said)?.habit ?? place.said) + (place.day.map { ", you said on \($0)" } ?? "")
            return place.app.map { "In \($0), \(words)." } ?? words.prefix(1).uppercased() + words.dropFirst() + "."
        }.joined(separator: " ")
    }

    public static func refused(_ refusal: Remembered.Refusal) -> String {
        switch refusal {
        case .tooLong: "That's too long for me to keep. Can you say it in one short sentence?"
        case .secret: "That sounds like a password or a number to keep safe, so I won't write it down."
        case .full: "I have no room for more. Take something off the list first."
        case let .fullFor(app): "I have no room for more about \(app). Take something off the list first."
        case .tooManyApps: "I have notes for \(inWords(Remembered.mostApps).lowercased()) apps already. Take some off the list first."
        }
    }

    // MARK: - Forgetting

    /// It says which, or nobody would notice that something else was meant.
    public static func forgotten(_ places: [Remembered.Place]) -> String {
        guard let place = places.first, places.count == 1 else {
            let app = places.first?.app, isForOneApp = places.allSatisfy { $0.app == app }
            return isForOneApp ? app.map { "Okay, I forgot what was for \($0)." } ?? "Okay, I forgot those." : "Okay, I forgot those."
        }
        let text = place.said
        if Remembered.isName(text) { return "Okay, I forgot your name." }
        guard text.count <= longestEcho else { return "Okay, that's off the list." }
        if place.app == nil, let thing = ownThing(in: text) { return "Okay, I forgot your \(thing)." }
        guard let echo = SaidBack(text), !echo.isWish, echo.startsPlainly else {
            return "Okay, “\(text)” is off the list\(place.app.map { " for \($0)" } ?? "")."
        }
        return "Okay, I forgot that \(place.app.map { "in \($0) " } ?? "")\(echo.habit)."
    }

    /// "Call me Max" was taken back, and "Call me Sam" counts again.
    public static func again(_ text: String) -> String { "Okay, \(name(in: text) ?? "the old one") again." }

    private static func name(in text: String) -> String? {
        let said = SaidWords(text)
        return (said.after(["call", "me"]) ?? said.after(["my", "name", "is"]))?.said
    }

    /// "Email" in "My email is sam@example.com", which nobody wants to have read out.
    private static func ownThing(in text: String) -> String? {
        let said = SaidWords(text), subject = said.prefix(said.small.prefix { $0 != "is" }.count)
        let addresses: Set<String> = ["email", "address", "number", "phone", "website", "handle", "username", "link"]
        guard said.starts(with: ["my"]), subject.count < said.count, addresses.contains(subject.words.last?.small ?? "") else { return nil }
        return subject.dropFirst(1).said
    }

    private static let longestEcho = 80
    private static let mostReadOut = 3

    private static func inWords(_ count: Int) -> String {
        let formatter = NumberFormatter()
        (formatter.numberStyle, formatter.locale) = (.spellOut, Locale(identifier: "en_US"))
        let words = formatter.string(from: count as NSNumber) ?? "\(count)"
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
