/// An app on this Mac, as macOS calls it.
public struct KnownApp: Equatable, Hashable, Sendable {
    /// In the person's language: Mail is "Courrier" on a Mac in French.
    public let name: String
    /// The same in every language. Empty when it is not known.
    public let bundleID: String
    /// What the person said for it, if that is something else, such as "Chrome" for Google Chrome.
    public let said: String

    public init(name: String, bundleID: String, said: String = "") { (self.name, self.bundleID, self.said) = (name, bundleID, said) }

    public func isSame(as other: KnownApp) -> Bool {
        if !bundleID.isEmpty, !other.bundleID.isEmpty { return bundleID.lowercased() == other.bundleID.lowercased() }
        return name.lowercased() == other.name.lowercased()
    }

    func called(_ word: String) -> KnownApp { KnownApp(name: name, bundleID: bundleID, said: word.lowercased() == name.lowercased() ? "" : word) }
}

/// How the apps in a sentence are found. Both are only asked when the sentence is a wish to remember and speaks of an app.
public struct AppNames {
    /// The app that is called this, or nil for any other word.
    public let named: (String) -> KnownApp?
    /// Nil while it is Wisp, or when nobody can say.
    public let inFront: () -> KnownApp?

    public init(named: @escaping (String) -> KnownApp?, inFront: @escaping () -> KnownApp?) {
        (self.named, self.inFront) = (named, inFront)
    }

    /// Finds none.
    public static let none = AppNames(named: { _ in nil }, inFront: { nil })
}
