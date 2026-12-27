import AppKit
import HeadStartCore

public enum MacAppError: LocalizedError, Equatable {
    case notFound, notAnswering, keysDown

    public var errorDescription: String? {
        switch self {
        case .notFound: "There is no such app on this Mac."
        case .notAnswering: "The app did not come to the front."
        case .keysDown: "The app was not started, because Control and Option were still down."
        }
    }
}

/// What `MacApps` needs from the Mac. Tests put stand-ins here.
@MainActor
struct AppDesk {
    struct Running: Equatable {
        let name: String
        let place: URL
        let process: pid_t
    }

    var running: () -> [Running]
    var open: (URL) async throws -> Void
    var frontProcess: () -> pid_t?
    var hasWindow: @MainActor (pid_t) -> Bool
    /// Whether Control and Option are up.
    var areKeysUp: () -> Bool

    static let mac = AppDesk(
        running: {
            NSWorkspace.shared.runningApplications.compactMap { app in
                guard app.activationPolicy == .regular, app != .current, let name = app.localizedName,
                      let place = app.bundleURL else { return nil }
                return Running(name: name, place: place, process: app.processIdentifier)
            }
        },
        open: { place in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: place, configuration: configuration)
        },
        frontProcess: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        hasWindow: MacScreen.hasWindow(app:),
        areKeysUp: {
            CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskControl, .maskAlternate])
        }
    )
}

/// The apps on this Mac, by name, and the one early action: bringing one of them forward.
@MainActor
public final class MacApps {
    private enum Times {
        static let look: Duration = .milliseconds(30)
        static let keysUp: Duration = .milliseconds(500)
        static let front: Duration = .seconds(3)
        /// An app without a window may never show one.
        static let window: Duration = .milliseconds(500)
    }

    public nonisolated static let usualFolders = [
        URL(filePath: "/Applications"), URL(filePath: "/System/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
    ]

    private let folders: [URL]
    private let desk: AppDesk
    private let clock: any HeadStartClock
    private var installed: [String: URL] = [:]
    private var installedNames: [AppName] = []

    public convenience init(folders: [URL] = usualFolders) {
        self.init(folders: folders, desk: .mac, clock: SystemClock())
    }

    init(folders: [URL], desk: AppDesk, clock: any HeadStartClock) {
        self.folders = folders
        self.desk = desk
        self.clock = clock
    }

    /// Everything that can be named. Quick enough for every press.
    public var names: [AppName] {
        let running = desk.running().map(\.name)
        return running.map { AppName(name: $0, isRunning: true) } + installedNames.filter { !running.contains($0.name) }
    }

    /// Reads the application folders. Call it at the start, and now and then after that. Returns the folders that could not be
    /// read, which is normal for one that does not exist.
    @discardableResult
    public func refresh() async -> [URL: any Error] {
        let folders = folders
        let (found, names) = await Task.detached(priority: .utility) {
            let found = Self.apps(in: folders)
            return (found, found.apps.keys.sorted().map { AppName(name: $0, isRunning: false) })
        }.value
        (installed, installedNames) = (found.apps, names)
        return found.failures
    }

    /// Returns once the app is in front and shows a window. An app that is not running is started when Control and Option are
    /// up: some offer to repair themselves or to choose another library when Option is down. Nothing is opened any more once
    /// the task is cancelled.
    public func bringForward(_ app: AppName) async throws {
        let isRunning = desk.running().contains { $0.name == app.name }
        guard let place = desk.running().first(where: { $0.name == app.name })?.place ?? installed[app.name] else {
            throw MacAppError.notFound
        }
        if !isRunning, try await !waits(Times.keysUp, until: { self.desk.areKeysUp() }) { throw MacAppError.keysDown }
        try Task.checkCancellation()
        try await desk.open(place)
        guard try await waits(Times.front, until: { self.frontRunning(at: place) != nil }) else {
            throw MacAppError.notAnswering
        }
        _ = try await waits(Times.window) { self.frontRunning(at: place).map { self.desk.hasWindow($0) } ?? false }
    }

    private func frontRunning(at place: URL) -> pid_t? {
        let (front, place) = (desk.frontProcess(), place.resolvingSymlinksInPath())
        return desk.running().first { $0.process == front && $0.place.resolvingSymlinksInPath() == place }?.process
    }

    /// False if it did not happen in time.
    private func waits(_ limit: Duration, until isTrue: () -> Bool) async throws -> Bool {
        let end = clock.now + limit
        while !isTrue() {
            guard clock.now < end else { return false }
            try await clock.sleep(until: min(clock.now + Times.look, end))
        }
        return true
    }

    // MARK: - Application folders

    /// Also looks into the folders in there, such as Utilities, but no deeper.
    nonisolated static func apps(in folders: [URL]) -> (apps: [String: URL], failures: [URL: any Error]) {
        var apps: [String: URL] = [:]
        var failures: [URL: any Error] = [:]
        func add(_ folder: URL, isInner: Bool) {
            do {
                let items = try FileManager.default.contentsOfDirectory(
                    // Hidden ones count, too: macOS hides the link to Safari, which really is somewhere else.
                    at: folder, includingPropertiesForKeys: [.isDirectoryKey]
                )
                for item in items {
                    if item.pathExtension == "app" {
                        names(of: item).forEach { apps[$0] = apps[$0] ?? item }
                    } else if !isInner, !item.lastPathComponent.hasPrefix("."), try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                        add(item, isInner: true)
                    }
                }
            } catch {
                failures[folder] = error
            }
        }
        folders.forEach { add($0, isInner: false) }
        return (apps, failures)
    }

    /// The name of the file, and the one the Finder shows in the user's language.
    private nonisolated static func names(of app: URL) -> Set<String> {
        let shown = FileManager.default.displayName(atPath: app.path)
        return [app.deletingPathExtension().lastPathComponent, shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown]
    }
}
