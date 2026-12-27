// Which names count comes from Freefall's ApplicationNames.swift (MIT, see THIRD_PARTY.md).
import AppKit

/// Finds an app by the name Claude wrote: among the running ones first, then in the application folders.
struct AppFinder: Sendable {
    struct App: Equatable, Sendable {
        let url: URL
        var bundleID = ""
        /// In the user's language, so it may differ from the name of the file.
        var shownName = ""

        var fileName: String { url.deletingPathExtension().lastPathComponent }
    }

    var directories = Self.applicationFolders
    var running: @MainActor @Sendable () -> [App] = { Self.runningApps() }

    static let applicationFolders = [
        URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
    ]

    /// The app with exactly this name, without opening any Info.plist.
    func app(called name: String) async -> URL? {
        if let app = Self.same(name, in: await running()) { return app.url }
        return Self.same(name, in: installed().map { App(url: $0) })?.url
    }

    func app(named name: String) async -> URL? {
        if let app = await app(called: name) { return app }
        let (running, files) = (await running(), installed())
        // Only now, because it opens every app's Info.plist.
        let apps = files.map { file in
            let shownName = FileManager.default.displayName(atPath: file.path)
            return App(url: file, bundleID: Bundle(url: file)?.bundleIdentifier ?? "", shownName: shownName)
        }
        return (Self.same(name, in: apps) ?? Self.onlyOne(withWordsOf: name, in: running + apps))?.url
    }

    func runningApp(named name: String) async -> URL? {
        let running = await running()
        return (Self.same(name, in: running) ?? Self.onlyOne(withWordsOf: name, in: running))?.url
    }

    /// The apps in the folders and one folder further down.
    func installed() -> [URL] {
        directories.flatMap { directory -> [URL] in
            // A folder that is missing or closed to Wisp has no app to open, so the search goes on.
            guard let files = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: nil, options: .skipsPackageDescendants, errorHandler: { _, _ in true }
            ) else { return [] }
            // Hidden files count too: macOS hides the link to Safari, which really is somewhere else.
            return files.compactMap { file in
                if files.level >= 2 { files.skipDescendants() }
                return (file as? URL).flatMap { $0.pathExtension.lowercased() == "app" ? $0 : nil }
            }
        }
    }

    // MARK: - Names

    static func same(_ name: String, in apps: [App]) -> App? {
        let wanted = plain(name)
        guard !wanted.isEmpty else { return nil }
        return apps.first { [$0.fileName, $0.bundleID, $0.shownName].map(plain).contains(wanted) }
    }

    /// The app whose name has all these words, as "Google Chrome" has for "Chrome" and "Visual Studio Code" for "VS Code".
    /// Nil when there are several.
    static func onlyOne(withWordsOf name: String, in apps: [App]) -> App? {
        let wanted = words(name)
        guard !wanted.isEmpty else { return nil }
        let fitting = apps.filter { app in
            [app.fileName, app.shownName].contains { shown in
                let words = words(shown)
                return wanted.allSatisfy { words.contains($0) || shortens($0, words) }
            }
        }
        return Set(fitting.map { $0.url.resolvingSymlinksInPath().path }).count == 1 ? fitting.first : nil
    }

    /// Whether it is made of the first letters of words that follow each other.
    private static func shortens(_ short: String, _ words: [String]) -> Bool {
        short.count > 1 && String(words.compactMap(\.first)).contains(short)
    }

    private static func words(_ name: String) -> [String] {
        plain(name).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Some names hold characters nobody sees: WhatsApp's starts with a mark for the writing direction.
    private static func plain(_ name: String) -> String {
        let visible = String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .format }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return visible.hasSuffix(".app") ? String(visible.dropLast(4)) : visible
    }

    @MainActor
    private static func runningApps() -> [App] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app != .current, let url = app.bundleURL else { return nil }
            return App(url: url, bundleID: app.bundleIdentifier ?? "", shownName: app.localizedName ?? "")
        }
    }
}
