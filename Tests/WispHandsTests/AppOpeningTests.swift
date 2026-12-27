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
            open: { item, reply in
                log.items.append(item)
                if let answer { reply(answer) }
            }, frontApp: {
                log.looks += 1
                return log.looks > looks ? 7 : 1
            }, comesToFront: { _ in !isInMenuBar(log.looks) }, keyboardApp: { keyboard }, opener: { _ in isRunning ? 7 : nil },
            view: { _ in
                log.views += 1
                return views.isEmpty ? nil : Workspace.View(window: nil, title: views[min(log.views, views.count) - 1])
            }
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
        let effect = try await launcher.open(.app("Notes"), through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.looks, 6)
        guard case let .app(url) = log.items.first else { return XCTFail("no app was opened") }
        XCTAssertEqual(url.lastPathComponent, "Notes.app")
    }

    func testAMenuBarAppIsOnlyReadyOnceItHasTheKeyboard() async throws {
        let log = Log()
        let silent = launcher(log, answer: .success(7), frontAfter: .max, isInMenuBar: { _ in true })
        let effect = try await silent.open(.app("Notes"), through: gate())
        XCTAssertEqual(effect, .notInSight(nil), "the keys would still go to the app that was in front before")
        XCTAssertEqual(log.looks, AppLauncher.looksForKeyboard)
        let typing = launcher(Log(), answer: .success(7), frontAfter: .max, isInMenuBar: { _ in true }, keyboard: 7)
        let ready = try await typing.open(.app("Notes"), through: gate())
        XCTAssertEqual(ready, .opened(7))
    }

    func testAnAppThatOnlyStartsInTheMenuBarIsWaitedFor() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(7), frontAfter: 60, isInMenuBar: { $0 < 10 })
        let effect = try await launcher.open(.app("Notes"), through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.looks, 61)
    }

    /// Safari in front with a page: the next step must not hit that page while the server is still answering.
    func testAPageInABrowserThatWasThereIsWaitedFor() async throws {
        let link = OpenRequest.link(try XCTUnwrap(URL(string: "https://example.com/form")))
        let log = Log()
        let loading = launcher(log, answer: .success(7), isRunning: true, views: ["News", "News", "News", "Form"])
        let effect = try await loading.open(link, through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.views, 4)
        let stuck = launcher(Log(), answer: .success(7), isRunning: true, views: ["News"])
        let unseen = try await stuck.open(link, through: gate())
        XCTAssertEqual(unseen, .notInSight(7))
        let fresh = launcher(Log(), answer: .success(7), views: ["News"])
        let first = try await fresh.open(link, through: gate())
        XCTAssertEqual(first, .opened(7), "a browser that was not running shows nothing old")
    }

    func testAFolderThatIsOpenAlreadyIsNotWaitedFor() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(7), isRunning: true, views: ["Office"])
        let effect = try await launcher.open(.folder(folder.appending(path: "Office").path), through: gate())
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(log.views, 1)
    }

    func testANameThatLooksLikeASiteIsOneUnlessAnAppIsCalledThat() async throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "zoom.us.app"), withIntermediateDirectories: true)
        let log = Log()
        let launcher = launcher(log, answer: .success(7))
        for name in ["github.com", "zoom.us"] { _ = try await launcher.open(.app(name), through: gate()) }
        XCTAssertEqual(log.items.first, .link(try XCTUnwrap(URL(string: "https://github.com"))))
        guard case let .app(url) = log.items.last else { return XCTFail("no app was opened") }
        XCTAssertEqual(url.lastPathComponent, "zoom.us.app")
    }

    func testOpensLinksAndFoldersButNoFiles() async throws {
        let log = Log(), link = try XCTUnwrap(URL(string: "https://example.com"))
        let launcher = launcher(log, answer: .success(7))
        _ = try await launcher.open(.link(link), through: gate())
        _ = try await launcher.open(.folder(folder.appending(path: "Office").path), through: gate())
        XCTAssertEqual(log.items.first, .link(link))
        XCTAssertEqual(log.items.count, 2)
        for path in ["missing", "Notes.app", "Notes.app/Contents/Info.plist"] {
            await assertFails(HandsFailure.system("no such folder")) {
                try await launcher.open(.folder(self.folder.appending(path: path).path), through: self.gate())
            }
        }
        XCTAssertEqual(log.items.count, 2)
    }

    func testFailuresAreToldWithoutNames() async {
        let refused = launcher(Log(), answer: .failure(CocoaError(.fileNoSuchFile)))
        await assertFails(HandsFailure.system("macOS could not open it, error 4")) {
            try await refused.open(.app("Notes"), through: self.gate())
        }
        let silent = launcher(Log(), answer: nil)
        await assertFails(HandsFailure.notAnswering) { try await silent.open(.app("Notes"), through: self.gate()) }
        await assertFails(HandsFailure.noSuchApp) { try await silent.open(.app("Nothing"), through: self.gate()) }
        await assertFails(HandsFailure.noSuchApp) { try await silent.focus("Notes", through: self.gate()) }
    }

    func testNothingOpensAfterAStop() async throws {
        let log = Log(), gate = gate()
        try gate.stop(.app)
        let launcher = launcher(log, answer: nil)
        await assertFails(HandsStopped(reason: .app)) { try await launcher.open(.app("Notes"), through: gate) }
        XCTAssertEqual(log.items, [])
    }
}
