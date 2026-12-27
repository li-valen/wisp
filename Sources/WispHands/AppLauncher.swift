import AppKit
import os
import WispHandsCore

/// Brings apps to the front. Returns when they are there.
protocol AppOpening: Sendable {
    func open(_ request: OpenRequest, through gate: InputGate) async throws
    /// Only for an app that is running.
    func focus(_ name: String, through gate: InputGate) async throws
}

/// What `AppLauncher` needs from `NSWorkspace`, so that tests open nothing.
struct Workspace: Sendable {
    enum Item: Equatable, Sendable {
        case app(URL), folder(URL), link(URL)
    }

    struct Opened: Sendable {
        let pid: pid_t
        /// False for an app that lives in the menu bar only.
        let comesToFront: Bool
    }

    typealias Answer = @Sendable (Result<Opened, any Error>) -> Void

    let open: @MainActor @Sendable (Item, @escaping Answer) -> Void
    let frontApp: @MainActor @Sendable () -> pid_t?
}

struct AppLauncher: AppOpening {
    private static let look: Duration = .milliseconds(20)
    static let looks = Int(HandsTiming.launch / look)

    var finder = AppFinder()
    var workspace = Workspace.live
    var sleep = InputRunner.exactSleep

    func open(_ request: OpenRequest, through gate: InputGate) async throws {
        switch request {
        case let .link(url): try await bringUp(.link(url), through: gate)
        case let .folder(path): try await bringUp(.folder(try Self.folder(at: path)), through: gate)
        case let .app(name): try await bringUp(await finder.app(named: name), through: gate)
        }
    }

    func focus(_ name: String, through gate: InputGate) async throws {
        try await bringUp(await finder.runningApp(named: name), through: gate)
    }

    private func bringUp(_ app: URL?, through gate: InputGate) async throws {
        guard let app else { throw HandsFailure.noSuchApp }
        try await bringUp(.app(app), through: gate)
    }

    private func bringUp(_ item: Workspace.Item, through gate: InputGate) async throws {
        let answer = OSAllocatedUnfairLock<Result<Workspace.Opened, any Error>?>(initialState: nil)
        try await MainActor.run {
            try gate.check()
            workspace.open(item) { result in answer.withLock { $0 = result } }
        }
        // The answer may never come, for example while macOS asks whether a new app may be opened.
        for _ in 0..<Self.looks {
            try gate.check()
            if let opened = try Self.opened(answer.withLock { $0 }) {
                let front = await workspace.frontApp()
                if !opened.comesToFront || front == opened.pid { return }
            }
            try await sleep(Self.look)
        }
        throw HandsFailure.notAnswering
    }

    /// macOS puts names and addresses into its messages, so only the number goes on.
    private static func opened(_ answer: Result<Workspace.Opened, any Error>?) throws -> Workspace.Opened? {
        switch answer {
        case nil: return nil
        case let .success(opened): return opened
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

extension Workspace {
    static let live = Workspace(
        open: { item, answer in
            let configuration = NSWorkspace.OpenConfiguration()
            // The only way for an app that is not in front itself, as Wisp never is. Also right for one that is running.
            configuration.activates = true
            let done: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { app, error in
                answer(app.map { .success(Opened(pid: $0.processIdentifier, comesToFront: $0.activationPolicy == .regular)) }
                    ?? .failure(error ?? CocoaError(.fileNoSuchFile)))
            }
            switch item {
            case let .app(url):
                NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: done)
            case let .link(url):
                NSWorkspace.shared.open(url, configuration: configuration, completionHandler: done)
            case let .folder(url):
                let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
                NSWorkspace.shared.open([url], withApplicationAt: finder, configuration: configuration, completionHandler: done)
            }
        },
        frontApp: { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    )
}
