import AppKit
import os
import WispHandsCore

/// Opens apps, pages and folders. Returns when they are there.
protocol AppOpening: Sendable {
    /// Opens a page behind before a step asks for it.
    func openAhead(_ address: String) async
    /// - Parameter mayComeForward: Whether that may be in front. Not once the person has gone on with something else.
    func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect
    /// Only for an app that is running.
    func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect
    /// Whether the app that would open it is in front.
    func isInFront(_ request: OpenRequest) async -> Bool
}

struct AppLauncher: AppOpening {
    private static let look: Duration = .milliseconds(20)
    static let looks = Int(HandsTiming.launch / look)
    /// How often to look whether an app from the menu bar has taken the keyboard: half a second.
    static let looksForKeyboard = 25
    /// Asking for the title of a window costs more, so that happens less often.
    static let lookAtPage: Duration = .milliseconds(40)
    static let looksAtPage = Int(HandsTiming.page / lookAtPage)

    var finder = AppFinder()
    var workspace = Workspace.live
    var sleep = InputRunner.exactSleep
    /// How long ago the person pressed, clicked or scrolled something.
    var sinceInput: @Sendable () -> Duration = { .seconds(60) }
    var fronts = FrontSwitch.none
    /// What goes on when the next thing that they say ends the step.
    var starting = StillStarting()
    /// For a page or folder in the very app that they are using. Without it, that is not opened.
    var beside: OwnWindow?
    /// What was opened before a step asked for it.
    var ready = ReadyPage()
    /// Opens a page in a tab that nobody is looking at, and says whether it could.
    var behind: @Sendable (URL, pid_t) -> Bool = { _, _ in false }
    /// The app that the task works in, where it lies. Only that one opens a document.
    var ownApp: @Sendable () -> URL? = { nil }

    func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
        let isAwaited = isAwaited(mayComeForward), item = try await item(for: request)
        if let effect = try await showReady(item, isAwaited: isAwaited, through: gate) { return effect }
        let title: String? = switch item {
        case let .folder(url), let .document(url, _): FileManager.default.displayName(atPath: url.path)
        case .app, .link: nil
        }
        return try await bringUp(item, called: title, isAwaited: isAwaited, through: gate)
    }

    private func item(for request: OpenRequest) async throws -> Workspace.Item {
        switch request {
        case let .link(url): return .link(url)
        case let .folder(path):
            if let document = try OwnDocument.at(path, for: ownApp()) { return document }
            return .folder(try Self.folder(at: path))
        case let .app(name):
            // "github.com" is mostly meant as an address, but zoom.us is an app.
            if let site = try OpenRequest.site(named: name), await finder.app(called: name) == nil { return .link(site) }
            return try Self.found(await finder.app(named: name))
        }
    }

    func isInFront(_ request: OpenRequest) async -> Bool {
        do {
            guard let app = await workspace.opener(try await item(for: request)) else { return false }
            return await workspace.frontApp() == app
        } catch { return false }  // there is nothing like that, and opening it says so
    }

    func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
        let isAwaited = isAwaited(mayComeForward), app = try Self.found(await finder.runningApp(named: name))
        return try await bringUp(app, called: nil, isAwaited: isAwaited, through: gate)
    }

    /// Whether they still wait for it, asked again later: finding the app takes a moment. Only what they do from now on is a sign that they do not. A click
    /// on "Go ahead" or the Return after a typed question may have been a moment ago.
    private func isAwaited(_ mayComeForward: Bool) -> @Sendable () -> Bool {
        { [sinceInput, begin = ContinuousClock.now] in mayComeForward && sinceInput() >= begin.duration(to: .now) }
    }

    private static func found(_ app: URL?) throws -> Workspace.Item {
        guard let app else { throw HandsFailure.noSuchApp }
        return .app(app)
    }

    /// `title` is that of the window that will show it, if it is known.
    private func bringUp(
        _ item: Workspace.Item, called title: String?, isAwaited: @escaping @Sendable () -> Bool, through gate: InputGate
    ) async throws -> HandsEffect {
        let opener = await workspace.opener(item)
        // For somebody who has gone on, a tab behind is best of all: nothing comes forward, and nobody's keys are held.
        if !isAwaited(), let opener, case let .link(url) = item, ["http", "https"].contains(url.scheme?.lowercased()), behind(url, opener) { return .opened(opener) }
        // It would add a tab to the window that they are writing in, over their text.
        if !isAwaited(), let opener, await workspace.frontApp() == opener {
            // Of a document nobody knows whether it gets a window of its own.
            if case .document = item { throw HandsFailure.theirWindow }
            guard let beside else { throw HandsFailure.theirWindow }
            if let theirs = try beside.theirs(in: opener) { return try await beside.open(item, beside: theirs, in: opener, through: gate) }
        }
        let before = opener.flatMap(workspace.view)
        // Until an app in the menu bar shows something, the task stays where it is: everything else on the screen can still be used.
        let effect = try await openAndWait(item, isAwaited: isAwaited, through: gate)
        // An app that was there already still shows what it showed before, and the next step would hit that.
        guard case let .opened(app, _) = effect, app == opener, let before, before.title != title else { return effect }
        for _ in 0..<Self.looksAtPage {
            try gate.check()
            if let now = workspace.view(app), now != before { return .opened(app) }
            try await sleep(Self.lookAtPage)
        }
        return .notInSight(app)
    }

    /// The process that has opened it, once that has the keyboard, or once it has a window if the person has gone on or macOS does not let it come. Not in
    /// sight without a process for an app that stays in the menu bar, and with one if it shows no window.
    private func openAndWait(_ item: Workspace.Item, isAwaited: @escaping @Sendable () -> Bool, through gate: InputGate) async throws -> HandsEffect {
        let answer = Answer(initialState: nil)
        var arrival = try await MainActor.run {
            try gate.check()
            // They may be typing somewhere else once it has started. So it does that behind, and is called to the front then.
            let isStarting = workspace.hasToStart(item)
            defer { workspace.open(item, isAwaited() && !isStarting) { result in answer.withLock { $0 = result } } }
            return Arrival(before: workspace.frontApp(), isStarting: isStarting)
        }
        // The answer may never come, for example while macOS asks whether a new app may be opened.
        while arrival.looks < Self.looks {
            do { try gate.check() } catch {
                // A task that they have ended opens nothing for them any more.
                goesOn(arrival, answer, isWanted: gate.stopReason == .app && ShortDoing.isOn, isAwaited: isAwaited)
                throw error
            }
            if let effect = try await look(for: &arrival, answer, isAwaited: isAwaited) { return effect }
            try await sleep(Self.look)
        }
        guard let opened = arrival.opened else { throw HandsFailure.notAnswering }
        return workspace.hasWindow(opened) ? .opened(opened) : .notInSight(opened)
    }

    private typealias Answer = OSAllocatedUnfairLock<Result<pid_t, any Error>?>

    /// How far something is that opens.
    private struct Arrival: Sendable {
        let before: pid_t?, isStarting: Bool
        var looks = 0, looksWithoutWindow = 0, calls = FrontCalls(), opened: pid_t?
    }

    /// Nil as long as it is not there.
    private func look(for arrival: inout Arrival, _ answer: Answer, isAwaited: @Sendable () -> Bool) async throws -> HandsEffect? {
        arrival.looks += 1
        guard let app = try Self.opened(answer.withLock { $0 }) else { return nil }
        arrival.opened = app
        let front = await workspace.frontApp()
        if front == app { return .opened(app) }
        // They have gone on to something else, before it or since.
        let isWanted = front == arrival.before && isAwaited()
        if !isWanted, workspace.hasWindow(app) { return .opened(app) }
        if isWanted, arrival.isStarting, await !call(app, arrival.calls.next { workspace.hasWindow(app) }) { return .opened(app) }
        guard await !workspace.comesToFront(app) else { return nil }
        if workspace.keyboardApp() == app { return .opened(app) }
        arrival.looksWithoutWindow += 1
        return arrival.looksWithoutWindow >= Self.looksForKeyboard ? .notInSight(nil) : nil
    }

    /// The next thing that they have said has ended the step. Holding the keys to talk is no use of another app, so it still comes to the front for them.
    private func goesOn(_ arrival: Arrival, _ answer: Answer, isWanted: Bool, isAwaited: @escaping @Sendable () -> Bool) {
        starting.goesOn(isWanted: isWanted, sinceUse: sinceInput) { [self] isCurrent in
            var arrival = arrival
            while arrival.looks < Self.looks {
                try await starting.waitsForSteps()
                if let effect = try await look(for: &arrival, answer, isAwaited: { isCurrent() && isAwaited() }) { return effect }
                try await sleep(Self.look)
            }
            return .notInSight(arrival.opened)
        }
    }

    /// False once it is certain that it does not come.
    private func call(_ app: pid_t, _ call: FrontCalls.Call) async -> Bool {
        switch call {
        case .notNow: break
        case .politely: await fronts.give(to: app)
        case .again: await workspace.bring(app)
        case .enough: return false
        }
        return true
    }

    /// macOS puts names and addresses into its messages, so only the number goes on.
    static func opened(_ answer: Result<pid_t, any Error>?) throws -> pid_t? {
        switch answer {
        case nil: return nil
        case let .success(app): return app
        case let .failure(error): throw HandsFailure.system("macOS could not open it, error \((error as NSError).code)")
        }
    }

    /// Only a folder. A file is `OwnDocument`, and an app at a path is not opened: it could be anything that was once downloaded.
    static func folder(at path: String) throws -> URL {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              !NSWorkspace.shared.isFilePackage(atPath: url.path) else { throw HandsFailure.system("no such folder") }
        return url
    }
}
