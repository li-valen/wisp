import Foundation
import WispHandsCore

/// The app that somebody means who says its name in a sentence, such as "in Mail" or "in VS Code".
///
/// Stricter than what Claude may write after "open", because "in time" and "in studio" name no app: one word has to be the whole name, but
/// for the maker in front of it. Only looks into the application folders when it is asked, and once for all names of a sentence.
@MainActor
public final class SpokenApps {
    private static let makers = ["Google", "Microsoft", "Adobe"]
    private let finder: AppFinder
    private lazy var apps = finder.running() + finder.installed().map { AppFinder.App(url: $0, shownName: FileManager.default.displayName(atPath: $0.path)) }

    public convenience init() { self.init(finder: AppFinder()) }

    init(finder: AppFinder) { self.finder = finder }

    public func app(called name: String) -> FrontApp? {
        let names = [name] + Self.makers.map { "\($0) \(name)" }
        let same = names.lazy.compactMap { [apps] in AppFinder.same($0, in: apps) }.first
        return (same ?? (name.contains(" ") ? AppFinder.onlyOne(withWordsOf: name, in: apps) : nil)).map(Self.known)
    }

    private static func known(_ app: AppFinder.App) -> FrontApp {
        let shown = [app.shownName, app.fileName].map(plain).first { !$0.isEmpty } ?? ""
        return FrontApp(name: shown, bundleID: app.bundleID.isEmpty ? Bundle(url: app.url)?.bundleIdentifier ?? "" : app.bundleID)
    }

    /// WhatsApp's name starts with a mark that nobody sees, and the Finder may show the ending.
    private static func plain(_ name: String) -> String {
        let shown = String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        return shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }
}
