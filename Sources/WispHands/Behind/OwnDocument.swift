import AppKit
import UniformTypeIdentifiers
import WispHandsCore

/// A document that the app of the task opens. No other app is started for it, so nothing runs that was not running, and what runs programs gets none.
enum OwnDocument {
    /// Nil if there is no file, or no app of a task. Throws for one that is not opened.
    static func at(_ path: String, for app: URL?, opens: (URL, URL) -> Bool = canOpen) throws -> Workspace.Item? {
        guard let app else { return nil }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath()
        let values: URLResourceValues
        do { values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey, .quarantinePropertiesKey]) } catch { return nil }
        // Some documents are folders that look like one file.
        if values.isDirectory == true, values.contentType?.conforms(to: .package) != true { return nil }
        guard isDocument(url, values), !runsPrograms(app), opens(url, app) else { throw HandsFailure.system("that file is not opened: ask them to do it") }
        return .document(url, in: app)
    }

    /// Where the app of the task lies. Nil without a task, and when it does not answer.
    static func app(of desktop: some AccessDesktop) -> URL? {
        do { return try desktop.eventTarget().flatMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleURL } } catch { return nil }
    }

    private static func isDocument(_ url: URL, _ values: URLResourceValues) -> Bool {
        // What was once downloaded could be anything, and what is hidden is no document.
        guard values.quarantineProperties == nil, !url.pathComponents.contains(where: { $0.hasPrefix(".") }), let type = values.contentType else { return false }
        if values.isDirectory != true, FileManager.default.isExecutableFile(atPath: url.path) { return false }
        return !programs.contains(where: type.conforms)
    }

    private static let programs: [UTType] = [.executable, .script, .application, .bundle, .diskImage, .internetLocation, .aliasFile, .symbolicLink].compactMap { $0 }

    private static func runsPrograms(_ app: URL) -> Bool {
        guard let id = Bundle(url: app)?.bundleIdentifier else { return true }
        return LeftOutApps.contains(id) || running.contains(id)
    }

    private static let running: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts", "com.apple.installer",
        "com.apple.archiveutility", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "dev.warp.Warp-Stable",
    ]

    /// Whether the app says itself that it opens such files.
    static func canOpen(_ document: URL, _ app: URL) -> Bool {
        let own = app.resolvingSymlinksInPath().path
        return NSWorkspace.shared.urlsForApplications(toOpen: document).contains { $0.resolvingSymlinksInPath().path == own }
    }
}
