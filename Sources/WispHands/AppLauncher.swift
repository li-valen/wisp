import AppKit
import os
import WispHandsCore

/// Brings apps to the front. Returns when they are there.
protocol AppOpening: Sendable {
    func open(_ request: OpenRequest, through gate: InputGate) async throws -> HandsEffect
    /// Only for an app that is running.
    func focus(_ name: String, through gate: InputGate) async throws -> HandsEffect
}

struct AppLauncher: AppOpening {
    private static let look: Duration = .milliseconds(20)
    static let looks = Int(HandsTiming.launch / look)
    /// How often to look whether an app from the menu bar has taken the keyboard: half a second.
    static let looksForKeyboard = 25
    /// Asking for the title of a window costs more, so that happens less often.
    private static let lookAtPage: Duration = .milliseconds(40)
    static let looksAtPage = Int(HandsTiming.page / lookAtPage)

    var finder = AppFinder()
    var workspace = Workspace.live
    var sleep = InputRunner.exactSleep

    func open(_ request: OpenRequest, through gate: InputGate) async throws -> HandsEffect {
        switch request {
        case let .link(url): return try await bringUp(.link(url), through: gate)
        case let .folder(path):
            let url = try Self.folder(at: path)
            return try await bringUp(.folder(url), called: FileManager.default.displayName(atPath: url.path), through: gate)
        case let .app(name):
            // "github.com" is mostly meant as an address, but zoom.us is an app.
            if let site = try OpenRequest.site(named: name), await finder.app(called: name) == nil {
                return try await bringUp(.link(site), through: gate)
            }
            return try await bringUp(await finder.app(named: name), through: gate)
        }
    }

    func focus(_ name: String, through gate: InputGate) async throws -> HandsEffect {
        try await bringUp(await finder.runningApp(named: name), through: gate)
    }

    private func bringUp(_ app: URL?, through gate: InputGate) async throws -> HandsEffect {
        guard let app else { throw HandsFailure.noSuchApp }
        return try await bringUp(.app(app), through: gate)
    }

    /// `title` is that of the window that will show it, if it is known.
    private func bringUp(
        _ item: Workspace.Item, called title: String? = nil, through gate: InputGate
    ) async throws -> HandsEffect {
        let opener = await workspace.opener(item)
        let before = opener.flatMap(workspace.view)
        // Until an app in the menu bar shows something, the task stays where it is: everything else on the screen can still be used.
        guard let app = try await openAndWait(item, through: gate) else { return .notInSight(nil) }
        // An app that was there already still shows what it showed before, and the next step would hit that.
        guard app == opener, let before, before.title != title else { return .opened(app) }
        for _ in 0..<Self.looksAtPage {
            try gate.check()
            if let now = workspace.view(app), now != before { return .opened(app) }
            try await sleep(Self.lookAtPage)
        }
        return .notInSight(app)
    }

    /// The process that has opened it, once that has the keyboard. Nil for an app that stays in the menu bar.
    private func openAndWait(_ item: Workspace.Item, through gate: InputGate) async throws -> pid_t? {
        let answer = OSAllocatedUnfairLock<Result<pid_t, any Error>?>(initialState: nil)
        try await MainActor.run {
            try gate.check()
            workspace.open(item) { result in answer.withLock { $0 = result } }
        }
        var looksWithoutWindow = 0
        // The answer may never come, for example while macOS asks whether a new app may be opened.
        for _ in 0..<Self.looks {
            try gate.check()
            if let app = try Self.opened(answer.withLock { $0 }) {
                if await workspace.frontApp() == app { return app }
                if await !workspace.comesToFront(app) {
                    if workspace.keyboardApp() == app { return app }
                    looksWithoutWindow += 1
                    if looksWithoutWindow >= Self.looksForKeyboard { return nil }
                }
            }
            try await sleep(Self.look)
        }
        throw HandsFailure.notAnswering
    }

    /// macOS puts names and addresses into its messages, so only the number goes on.
    private static func opened(_ answer: Result<pid_t, any Error>?) throws -> pid_t? {
        switch answer {
        case nil: return nil
        case let .success(app): return app
        case let .failure(error): throw HandsFailure.system("macOS could not open it, error \((error as NSError).code)")
        }
    }

    /// Only a folder. A file or an app at a path is not opened: it could be anything that was once downloaded.
    static func folder(at path: String) throws -> URL {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              !NSWorkspace.shared.isFilePackage(atPath: url.path) else { throw HandsFailure.system("no such folder") }
        return url
    }
}
