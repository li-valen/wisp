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
    }

    private func launcher(
        _ log: Log, answer: Result<Workspace.Opened, any Error>?, frontAfter looks: Int = 0
    ) -> AppLauncher {
        let workspace = Workspace(
            open: { item, reply in
                log.items.append(item)
                if let answer { reply(answer) }
            }, frontApp: {
                log.looks += 1
                return log.looks > looks ? 7 : 1
            }
        )
        return AppLauncher(finder: finder(), workspace: workspace, sleep: { _ in })
    }

    private func gate() -> InputGate { InputGate(poster: HandsTestPoster()) }

    private func assertFails(_ expected: any Error & Equatable, _ work: () async throws -> Void, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("nothing was thrown", line: line)
        } catch { XCTAssertEqual(String(describing: error), String(describing: expected), line: line) }
    }

    func testOpeningIsDoneOnceTheAppIsInFront() async throws {
        let log = Log()
        let launcher = launcher(log, answer: .success(.init(pid: 7, comesToFront: true)), frontAfter: 5)
        try await launcher.open(.app("Notes"), through: gate())
        XCTAssertEqual(log.looks, 6)
        guard case let .app(url) = log.items.first else { return XCTFail("no app was opened") }
        XCTAssertEqual(url.lastPathComponent, "Notes.app")
    }

    func testAMenuBarAppNeverComesToTheFront() async throws {
        let launcher = launcher(Log(), answer: .success(.init(pid: 99, comesToFront: false)))
        try await launcher.open(.app("Notes"), through: gate())
    }

    func testOpensLinksAndFoldersButNoFiles() async throws {
        let log = Log(), link = try XCTUnwrap(URL(string: "https://example.com"))
        let launcher = launcher(log, answer: .success(.init(pid: 7, comesToFront: true)))
        try await launcher.open(.link(link), through: gate())
        try await launcher.open(.folder(folder.appending(path: "Office").path), through: gate())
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
