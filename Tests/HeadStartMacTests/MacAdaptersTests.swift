import HeadStartCore
import HeadStartFakes
import XCTest
@testable import HeadStartMac

/// No app is opened and no window list is read here: the Mac is made up.
@MainActor
final class MacAdaptersTests: XCTestCase {
    private let clock = VirtualClock()
    private var log: [String] = []
    private var running: [AppDesk.Running] = []
    private var front: pid_t? = 1
    private var windows: Set<pid_t> = []
    private var areKeysUp = true
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "headstart-\(UUID().uuidString)")
        for path in ["Notes.app", "Utilities/Terminal.app", "Utilities/Old/Hidden.app", "Readme"] {
            try FileManager.default.createDirectory(at: folder.appending(path: path), withIntermediateDirectories: true)
        }
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func apps(opens: @escaping @MainActor (MacAdaptersTests, URL) -> Void) -> MacApps {
        let desk = AppDesk(
            running: { self.running },
            open: { place in
                self.log += ["open \(place.lastPathComponent) at \(Int(self.clock.now / .milliseconds(1)))"]
                opens(self, place)
            },
            frontProcess: { self.front }, hasWindow: { self.windows.contains($0) }, areKeysUp: { self.areKeysUp }
        )
        return MacApps(folders: [folder, folder.appending(path: "Missing")], desk: desk, clock: clock)
    }

    private func start(_ place: URL, as process: pid_t) {
        running += [AppDesk.Running(name: place.deletingPathExtension().lastPathComponent, place: place, process: process)]
        front = process
    }

    func testFindsAppsInTheFoldersAndOneLevelBelow() async {
        let apps = apps { _, _ in }
        let failures = await apps.refresh()
        XCTAssertEqual(apps.names.map(\.name), ["Notes", "Terminal"])
        XCTAssertEqual(failures.keys.map(\.lastPathComponent), ["Missing"])
        running = [AppDesk.Running(name: "Notes", place: folder.appending(path: "Notes.app"), process: 7)]
        XCTAssertEqual(apps.names, [AppName(name: "Notes", isRunning: true), AppName(name: "Terminal", isRunning: false)])
    }

    /// macOS hides the link to Safari in the folder of the apps, and the app that then runs is somewhere else.
    func testAnAppBehindAHiddenLinkIsFoundAndRecognized() async throws {
        let real = folder.appending(path: "Elsewhere/Safari.app")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = folder.appending(path: "Safari.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        XCTAssertEqual(chflags(link.path, 0), 0)
        XCTAssertEqual(lchflags(link.path, UInt32(UF_HIDDEN)), 0)
        let apps = apps { test, _ in
            test.start(real, as: 9)
            test.windows = [9]
        }
        await apps.refresh()
        XCTAssertTrue(apps.names.contains(AppName(name: "Safari", isRunning: false)))
        try await apps.bringForward(AppName(name: "Safari", isRunning: false))
        XCTAssertEqual(log, ["open Safari.app at 0"])
    }

    func testStartsAnAppOnlyWhenTheKeysAreUpAndWaitsForItsWindow() async throws {
        let apps = apps { $0.start($1, as: 9) }
        await apps.refresh()
        areKeysUp = false
        let opening = Task { try await apps.bringForward(AppName(name: "Notes", isRunning: false)) }
        await clock.run(until: .milliseconds(100))
        XCTAssertTrue(log.isEmpty)
        areKeysUp = true
        await clock.run(until: .milliseconds(200))
        XCTAssertEqual(log, ["open Notes.app at 120"])
        windows = [9]
        await clock.run(until: .milliseconds(240))
        try await opening.value
    }

    /// With Option down some apps would offer to repair themselves instead.
    func testAnAppIsNotStartedWhileTheKeysStayDown() async {
        let apps = apps { $0.start($1, as: 9) }
        await apps.refresh()
        areKeysUp = false
        let opening = Task { try await apps.bringForward(AppName(name: "Notes", isRunning: false)) }
        await clock.run(until: .seconds(3))
        let result = await opening.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? MacAppError, .keysDown) }
        XCTAssertTrue(log.isEmpty)
    }

    func testAnAppIsNotOpenedAnyMoreOnceItIsCancelled() async {
        let apps = apps { $0.start($1, as: 9) }
        await apps.refresh()
        areKeysUp = false
        let waiting = Task { try await apps.bringForward(AppName(name: "Notes", isRunning: false)) }
        await clock.run(until: .milliseconds(45))
        waiting.cancel()
        areKeysUp = true
        await clock.run(until: .seconds(3))
        let late = Task { try await apps.bringForward(AppName(name: "Notes", isRunning: false)) }
        late.cancel()
        for opening in [waiting, late] {
            let result = await opening.result
            XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        }
        XCTAssertTrue(log.isEmpty)
    }

    func testARunningAppIsBroughtForwardWithTheKeysDown() async throws {
        let place = folder.appending(path: "Notes.app")
        running = [AppDesk.Running(name: "Notes", place: place, process: 7)]
        let apps = apps { test, _ in (test.front, test.windows) = (7, [7]) }
        areKeysUp = false
        try await apps.bringForward(AppName(name: "Notes", isRunning: true))
        XCTAssertEqual(log, ["open Notes.app at 0"])
    }

    func testAnAppThatDoesNotComeOrDoesNotExistFails() async {
        let apps = apps { _, _ in }
        await apps.refresh()
        let opening = Task { try await apps.bringForward(AppName(name: "Notes", isRunning: false)) }
        await clock.run(until: .seconds(5))
        let result = await opening.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? MacAppError, .notAnswering) }
        do {
            try await apps.bringForward(AppName(name: "Nonsense", isRunning: false))
            XCTFail("there is no such app")
        } catch { XCTAssertEqual(error as? MacAppError, .notFound) }
    }

    func testTheMarkNamesTheFrontWindowByNumberAndPlaceOnly() {
        func window(_ number: Int, of app: pid_t, layer: Int = 0) -> [String: Any] {
            [
                kCGWindowNumber as String: number, kCGWindowOwnerPID as String: app, kCGWindowLayer as String: layer,
                kCGWindowName as String: "Secret", kCGWindowBounds as String: ["X": 1.0, "Y": 2.0, "Width": 3.0, "Height": 4.0],
            ]
        }
        let windows = [window(1, of: 5, layer: 25), window(2, of: 6), window(3, of: 5), window(4, of: 5)]
        XCTAssertEqual(MacScreen.front(app: 5, windows: windows), "5/3/1,2,3,4")
        XCTAssertEqual(MacScreen.front(app: 8, windows: windows), "8")
        XCTAssertEqual(MacScreen.front(app: nil, windows: windows), "")
    }

    func testTheSystemClockSleepsUntilTheMoment() async throws {
        let clock = SystemClock()
        let start = clock.now
        try await clock.sleep(until: start + .milliseconds(20))
        XCTAssertGreaterThanOrEqual(clock.now, start + .milliseconds(20))
        let sleeping = Task { try await clock.sleep(until: start + .seconds(60)) }
        sleeping.cancel()
        let result = await sleeping.result
        XCTAssertThrowsError(try result.get())
    }
}
