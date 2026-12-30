import WispHandsCore
import XCTest
@testable import WispHands

/// Finds and opens made-up apps. The real workspace is never asked to open anything.
final class AppOpeningTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-hands-\(UUID().uuidString)")
        for path in ["Notes.app/Contents", "Google Chrome.app", "Office/\u{200E}WhatsApp.app", "Office/Old/Deep.app", "readme"] {
            try FileManager.default.createDirectory(at: folder.appending(path: path), withIntermediateDirectories: true)
        }
        let link = folder.appending(path: "Safari.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "Office/Old/Deep.app"))
        XCTAssertEqual(lchflags(link.path, UInt32(UF_HIDDEN)), 0)
        let info = ["CFBundleIdentifier": "com.example.notes", "CFBundlePackageType": "APPL"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: folder.appending(path: "Notes.app/Contents/Info.plist"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func finder(running: [AppFinder.App] = []) -> AppFinder {
        AppFinder(directories: [folder, folder.appending(path: "missing")], running: { running })
    }

    private func app(_ name: String, shown: String = "") -> AppFinder.App {
        AppFinder.App(url: URL(fileURLWithPath: "/Applications/\(name).app"), shownName: shown)
    }

    // MARK: - Finding

    func testFindsAppsInTheFoldersAndOneFurtherDown() {
        let names = Set(finder().installed().map(\.lastPathComponent))
        XCTAssertEqual(names, ["Notes.app", "Google Chrome.app", "Safari.app", "\u{200E}WhatsApp.app"])
    }

    func testFindsAnAppByFileNameBundleOrPartOfItsName() async {
        let finder = finder()
        for (name, file) in [
            ("notes", "Notes.app"), ("Notes.app", "Notes.app"), ("com.example.Notes", "Notes.app"),
            ("WhatsApp", "\u{200E}WhatsApp.app"), ("Chrome", "Google Chrome.app"),
        ] {
            let found = await finder.app(named: name)
            XCTAssertEqual(found?.lastPathComponent, file, name)
        }
        for name in ["", "Chro", "Deep", "readme"] {
            let found = await finder.app(named: name)
            XCTAssertNil(found, name)
        }
    }

    func testAnAppIsFoundByTheFirstLettersOfItsName() {
        let apps = [app("Visual Studio Code"), app("Xcode"), app("Google Chrome")]
        for name in ["VS Code", "vsc", "VS"] {
            XCTAssertEqual(AppFinder.onlyOne(withWordsOf: name, in: apps)?.fileName, "Visual Studio Code", name)
        }
        // The first letters of words that do not follow each other, a single letter, and two apps that fit.
        for (name, apps) in [("VC", apps), ("V Code", apps), ("GC", apps + [app("Garden Calendar")])] {
            XCTAssertNil(AppFinder.onlyOne(withWordsOf: name, in: apps), name)
        }
    }

    func testARunningAppComesFirstAndItsShownNameCounts() async {
        let running = [app("TextEdit", shown: "Notes"), app("Calendar", shown: "Kalender")]
        let notes = await finder(running: running).app(named: "Notes")
        XCTAssertEqual(notes?.lastPathComponent, "TextEdit.app")
        let calendar = await finder(running: running).runningApp(named: "kalender")
        XCTAssertEqual(calendar?.lastPathComponent, "Calendar.app")
        let chrome = await finder(running: running).runningApp(named: "Google Chrome")
        XCTAssertNil(chrome, "installed, but not running")
    }

    func testWordsHaveToFitOnlyOneApp() {
        let apps = [app("Microsoft Word"), app("Microsoft Excel"), app("zoom.us")]
        XCTAssertEqual(AppFinder.onlyOne(withWordsOf: "word", in: apps), apps[0])
        XCTAssertEqual(AppFinder.onlyOne(withWordsOf: "Zoom", in: apps + apps), apps[2], "the same app twice is one")
        XCTAssertNil(AppFinder.onlyOne(withWordsOf: "Microsoft", in: apps))
        XCTAssertNil(AppFinder.onlyOne(withWordsOf: "…", in: apps))
    }

    // MARK: - Opening

    private final class Log: @unchecked Sendable {
        var items: [Workspace.Item] = []
        var looks = 0
        var views = 0
    }

    /// The process 7 is the one that opens things. `views` are the titles it shows, one for each look, and the last one stays.
    private func launcher(
        _ log: Log, answer: Result<pid_t, any Error>?, frontAfter looks: Int = 0, isInMenuBar: @escaping @Sendable (Int) -> Bool =
            { _ in false }, keyboard: pid_t = 1, isRunning: Bool = false, views: [String] = []
    ) -> AppLauncher {
        let workspace = Workspace(
            open: { item, _, reply in
                log.items.append(item)
                if let answer { reply(answer) }
            }, frontApp: {
                // Once before it opens anything.
                log.looks += 1
                return log.looks - 1 > looks ? 7 : 1
            }, comesToFront: { _ in !isInMenuBar(log.looks) }, keyboardApp: { keyboard }, opener: { _ in isRunning ? 7 : nil },
            view: { _ in
                log.views += 1
                return views.isEmpty ? nil : Workspace.View(window: nil, title: views[min(log.views, views.count) - 1])
            }, hasWindow: { _ in false }
        )
        return AppLauncher(finder: finder(), workspace: workspace, sleep: { _ in })
    }

    private func gate() -> InputGate { InputGate(poster: HandsTestPoster()) }

    private func assertFails(
        _ expected: any Error & Equatable, _ work: () async throws -> HandsEffect, line: UInt = #line
    ) async {
        do {
            _ = try await work()
            XCTFail("nothing was thrown", line: line)
        } catch { XCTAssertEqual(String(describing: error), String(describing: expected), line: line) }
    }

    func testOpeningIsDoneOnceTheAppIsInFront() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(7), frontAfter: 5)
        let effect = try await launcher.open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.looks, 7)
        guard case let .app(url) = log.items.first else { return XCTFail("no app was opened") }
        XCTAssertEqual(url.lastPathComponent, "Notes.app")
    }

    func testAMenuBarAppIsOnlyReadyOnceItHasTheKeyboard() async throws {
        let log = Log()
        let silent = launcher(log, answer: .success(7), frontAfter: .max, isInMenuBar: { _ in true })
        let effect = try await silent.open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .notInSight(nil), "the keys would still go to the app that was in front before")
        XCTAssertEqual(log.looks, 1 + AppLauncher.looksForKeyboard)
        let typing = launcher(Log(), answer: .success(7), frontAfter: .max, isInMenuBar: { _ in true }, keyboard: 7)
        let ready = try await typing.open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(ready, .opened(7))
    }

    func testAnAppThatOnlyStartsInTheMenuBarIsWaitedFor() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(7), frontAfter: 60, isInMenuBar: { $0 < 10 })
        let effect = try await launcher.open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.looks, 62)
    }

    /// Safari in front with a page: the next step must not hit that page while the server is still answering.
    func testAPageInABrowserThatWasThereIsWaitedFor() async throws {
        let link = OpenRequest.link(try XCTUnwrap(URL(string: "https://example.com/form")))
        let log = Log()
        let loading = launcher(log, answer: .success(7), isRunning: true, views: ["News", "News", "News", "Form"])
        let effect = try await loading.open(link, mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.views, 4)
        let stuck = launcher(Log(), answer: .success(7), isRunning: true, views: ["News"])
        let unseen = try await stuck.open(link, mayComeForward: true, through: gate())
        XCTAssertEqual(unseen, .notInSight(7))
        let fresh = launcher(Log(), answer: .success(7), views: ["News"])
        let first = try await fresh.open(link, mayComeForward: true, through: gate())
        XCTAssertEqual(first, .opened(7), "a browser that was not running shows nothing old")
    }

    func testAFolderThatIsOpenAlreadyIsNotWaitedFor() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(7), isRunning: true, views: ["Office"])
        let effect = try await launcher.open(.folder(folder.appending(path: "Office").path), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.views, 1)
    }

    func testANameThatLooksLikeASiteIsOneUnlessAnAppIsCalledThat() async throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "zoom.us.app"), withIntermediateDirectories: true)
        let log = Log()
        let launcher = launcher(log, answer: .success(7))
        for name in ["github.com", "zoom.us"] { _ = try await launcher.open(.app(name), mayComeForward: true, through: gate()) }
        XCTAssertEqual(log.items.first, .link(try XCTUnwrap(URL(string: "https://github.com"))))
        guard case let .app(url) = log.items.last else { return XCTFail("no app was opened") }
        XCTAssertEqual(url.lastPathComponent, "zoom.us.app")
    }

    func testOpensLinksAndFoldersButNoFiles() async throws {
        let log = Log(), link = try XCTUnwrap(URL(string: "https://example.com"))
        let launcher = launcher(log, answer: .success(7))
        _ = try await launcher.open(.link(link), mayComeForward: true, through: gate())
        _ = try await launcher.open(.folder(folder.appending(path: "Office").path), mayComeForward: true, through: gate())
        XCTAssertEqual(log.items.first, .link(link))
        XCTAssertEqual(log.items.count, 2)
        for path in ["missing", "Notes.app", "Notes.app/Contents/Info.plist"] {
            await assertFails(HandsFailure.system("no such folder")) {
                try await launcher.open(.folder(self.folder.appending(path: path).path), mayComeForward: true, through: self.gate())
            }
        }
        XCTAssertEqual(log.items.count, 2)
    }

    func testFailuresAreToldWithoutNames() async {
        let refused = launcher(Log(), answer: .failure(CocoaError(.fileNoSuchFile)))
        await assertFails(HandsFailure.system("macOS could not open it, error 4")) {
            try await refused.open(.app("Notes"), mayComeForward: true, through: self.gate())
        }
        let silent = launcher(Log(), answer: nil)
        await assertFails(HandsFailure.notAnswering) { try await silent.open(.app("Notes"), mayComeForward: true, through: self.gate()) }
        await assertFails(HandsFailure.noSuchApp) { try await silent.open(.app("Nothing"), mayComeForward: true, through: self.gate()) }
        await assertFails(HandsFailure.noSuchApp) { try await silent.focus("Notes", mayComeForward: true, through: self.gate()) }
    }

    func testNothingOpensAfterAStop() async throws {
        let log = Log(), gate = gate()
        try gate.stop(.app)
        let launcher = launcher(log, answer: nil)
        await assertFails(HandsStopped(reason: .app)) { try await launcher.open(.app("Notes"), mayComeForward: true, through: gate) }
        XCTAssertEqual(log.items, [])
    }

    // MARK: - Somebody who goes on with something else

    /// What the launcher has done, and who is in front meanwhile.
    final class Desk: @unchecked Sendable {
        var front: pid_t = 1, windows: Set<pid_t> = [], input: Duration = .seconds(60)
        var activated: [Bool] = [], looks = 0
        /// Of the window of the app that opens it, one for each look, and the last one stays.
        var titles: [String] = []
        /// Runs at each look, with its number.
        var onLook: (Desk, Int) -> Void = { _, _ in }
        /// Whether an app has to start for it, and which ones were called to the front then: politely, and by opening them once more.
        var starts = false, called: [pid_t] = [], broughtAt: [Int] = []
        /// Whether an app comes when it is called.
        var comes = true, comesWhenBrought = true, answers = true

        private var fronts: FrontSwitch {
            FrontSwitch(front: { [self] in front }, push: { [self] app in
                called.append(app)
                if comes { front = app }
            }, activate: { _ in }, bringUp: { _, _ in }, named: { _ in nil }, giveKeys: { _, _ in }, sleep: { _ in })
        }

        func launcher(_ finder: AppFinder, opener: pid_t? = nil, titles: [String] = []) -> AppLauncher {
            self.titles = titles
            return AppLauncher(finder: finder, workspace: Workspace(
                open: { [self] _, activates, reply in
                    activated.append(activates)
                    if answers { reply(.success(7)) }
                }, frontApp: { [self] in
                    looks += 1
                    onLook(self, looks)
                    return front
                }, comesToFront: { _ in true }, keyboardApp: { [self] in front }, opener: { _ in opener },
                view: { [self] _ in Workspace.View(window: nil, title: self.titles.count > 1 ? self.titles.removeFirst() : self.titles.first ?? "") },
                hasWindow: { [self] in windows.contains($0) }, hasToStart: { [self] _ in starts }, bring: { [self] app in
                    broughtAt.append(looks)
                    if comesWhenBrought { front = app }
                }
            ), sleep: { _ in }, sinceInput: { [self] in input }, fronts: fronts)
        }
    }

    func testAnAppIsOpenedBehindForSomebodyWhoHasGoneOn() async throws {
        let desk = Desk()
        desk.onLook = { desk, look in if look == 9 { desk.windows = [7] } }
        let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: false, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.activated, [false])
        XCTAssertEqual([desk.front, pid_t(desk.looks)], [1, 9], "it counts as there once it has a window")
    }

    /// Nothing is brought up and nobody's keys are held, also if they are using that very browser.
    func testAPageGoesIntoATabBehindForSomebodyWhoHasGoneOn() async throws {
        for (comes, isPossible) in [(false, true), (false, false), (true, true)] {
            let desk = Desk(), asked = CallNotes()
            (desk.windows, desk.front) = ([7], comes ? 7 : 1)
            var launcher = desk.launcher(finder(), opener: 7, titles: ["Before", "After"])
            launcher.behind = { url, app in
                asked.all.append("\(url) in \(app)")
                return isPossible
            }
            let effect = try await launcher.open(.link(XCTUnwrap(URL(string: "https://a.example/"))), mayComeForward: comes, through: gate())
            XCTAssertEqual(effect, .opened(7))
            XCTAssertEqual(asked.all, comes ? [] : ["https://a.example/ in 7"])
            XCTAssertEqual(desk.activated, comes ? [true] : isPossible ? [] : [false])
        }
    }

    /// Finding the app takes a moment.
    func testSomebodyWhoBeginsToTypeRightBeforeItKeepsTheFront() async throws {
        let desk = Desk()
        (desk.windows, desk.input) = ([7], .zero)
        let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.activated, [false])
    }

    /// The click on "Go ahead", or the Return after a typed question.
    func testWhatTheyDidRightBeforeTheStepIsNoSignThatTheyHaveGoneOn() async throws {
        let desk = Desk(), begin = ContinuousClock.now
        desk.windows = [7]
        desk.onLook = { desk, look in
            desk.input = .milliseconds(10) + begin.duration(to: .now)
            if look == 3 { desk.front = 7 }
        }
        desk.input = .milliseconds(10)
        _ = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(desk.activated, [true])
    }

    // MARK: - An app that has to start first

    /// Whoever types somewhere else by the time that it is there goes on typing there.
    func testAnAppStartsBehindAndIsCalledOnceItIsThere() async throws {
        let desk = Desk()
        desk.starts = true
        let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.activated, [false])
        XCTAssertEqual(desk.called, [7])
        XCTAssertEqual(desk.broughtAt, [])
        XCTAssertEqual(desk.front, 7)
    }

    func testSomebodyWhoTypesWhileItStartsKeepsTheFront() async throws {
        let desk = Desk()
        (desk.starts, desk.input) = (true, .zero)
        desk.onLook = { desk, look in if look == 9 { desk.windows = [7] } }
        let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.activated, [false])
        XCTAssertEqual(desk.called, [])
        XCTAssertEqual(desk.front, 1)
    }

    /// macOS may ignore the polite way.
    func testAnAppThatDoesNotComeIsOpenedOnceMore() async throws {
        let desk = Desk()
        (desk.starts, desk.comes) = (true, false)
        let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(desk.activated, [false], "a page would be there twice")
        XCTAssertEqual(desk.called, [7])
        XCTAssertEqual(desk.broughtAt, [2 + AppLauncher.looksForKeyboard], "after half a second, and once")
    }

    func testARunningAppIsWaitedForUntilItIsInFront() async throws {
        let desk = Desk()
        desk.windows = [7]
        desk.onLook = { desk, look in if look == 20 { desk.front = 7 } }
        _ = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
        XCTAssertEqual(desk.activated, [true])
        XCTAssertEqual(desk.looks, 20)
    }

    /// They asked for it, and look something up elsewhere while it starts.
    func testSomebodyWhoLeavesWhileItOpensDoesNotHoldItUp() async throws {
        for isTyping in [true, false] {
            let desk = Desk()
            desk.onLook = { desk, look in
                if look == 5 { if isTyping { desk.input = .zero } else { desk.front = 3 } }
                if look == 8 { desk.windows = [7] }
            }
            let effect = try await desk.launcher(finder()).open(.app("Notes"), mayComeForward: true, through: gate())
            XCTAssertEqual(effect, .opened(7))
            XCTAssertEqual(desk.looks, 8)
        }
    }

    /// It is open, and Claude looks before the next step.
    func testAnAppThatOpensNoWindowBehindIsNotInSight() async throws {
        let effect = try await Desk().launcher(finder()).open(.app("Notes"), mayComeForward: false, through: gate())
        XCTAssertEqual(effect, .notInSight(7))
    }

    /// A tab over what they are writing.
    func testALinkIsNotOpenedInTheWindowTheyUse() async throws {
        let link = OpenRequest.link(try XCTUnwrap(URL(string: "https://example.com"))), desk = Desk()
        (desk.front, desk.windows) = (7, [7])
        await assertFails(HandsFailure.theirWindow) {
            try await desk.launcher(self.finder(), opener: 7).open(link, mayComeForward: false, through: self.gate())
        }
        XCTAssertEqual(desk.activated, [])
        let watched = try await desk.launcher(finder(), opener: 7, titles: ["News", "Form"]).open(link, mayComeForward: true, through: gate())
        XCTAssertEqual(watched, .opened(7), "somebody who only watches wants to see it")
        desk.front = 1
        let behind = try await desk.launcher(finder(), opener: 7, titles: ["News", "Form"]).open(link, mayComeForward: false, through: gate())
        XCTAssertEqual(behind, .opened(7))
        XCTAssertEqual(desk.activated, [true, false])
    }
}
