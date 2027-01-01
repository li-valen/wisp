import CoreGraphics
@testable import WispHandsCore
import WispHandsFakes
import XCTest
@testable import Wisp

/// From the words to the file and the clipboard, with a made-up camera and a folder of the test.
@MainActor
final class ShotCommandTests: InstantTestCase {
    private final class Asked: @unchecked Sendable {
        var requests: [SnapshotRequest] = []
        var copied: [Data] = []
        var played: [Cue] = []
    }

    private struct Cues: CuePlaying {
        let asked: Asked
        func play(_ cue: Cue) { asked.played.append(cue) }
    }

    private let asked = Asked()
    private let shotFolder = FileManager.default.temporaryDirectory.appending(path: "shots-\(UUID().uuidString)", directoryHint: .isDirectory)

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: shotFolder)
        try await super.tearDown()
    }

    private func shooting() throws -> AppState {
        let asked = asked
        let clipboard = Clipboard(write: { item in
            asked.copied += [item.data(forType: .png)].compactMap { $0 }
            return true
        })
        let window = window
        let app = try app(NotedHands(), tools: {
            HandsTools(listing: window, hands: window, settling: Settled(), watcher: NotedWatcher(), poster: window, person: .away)
        }, clipboard: clipboard, cues: Cues(asked: asked))
        app.boardFolder = shotFolder
        app.camera.snapshot = { request in
            asked.requests.append(request)
            let picture = ShotPictureTests.picture(200, 100)
            guard case .window = request else { return Snapshot(image: picture, scale: 1, display: CGRect(x: 0, y: 0, width: 200, height: 100)) }
            return Snapshot(image: picture, scale: 1, app: "Notes", title: "Groceries")
        }
        return app
    }

    private struct Settled: ScreenSettling {
        func begin() {}
        func settle(_ moment: SettleMoment) {}
        func end() {}
    }

    private var saved: [String] { (try? FileManager.default.contentsOfDirectory(atPath: shotFolder.path).sorted()) ?? [] }

    func testTheWindowInFrontIsCopiedAndSaved() async throws {
        let app = try shooting()
        // Typed in the panel, so Wisp itself is in front for a moment.
        var looks = 0
        app.drawings.frontApp = { looks += 1; return looks < 3 ? nil : 77 }
        let news = try await app.takeShot(ShotWish(), circled: nil)
        _ = try await app.takeShot(ShotWish(), circled: nil)
        XCTAssertEqual(news, .shows(AppState.wordsForShot))
        XCTAssertEqual(asked.requests.first, .window(number: nil, pid: 77))
        XCTAssertEqual(saved.count, 2, "The second does not take the place of the first")
        XCTAssertTrue(saved.allSatisfy { $0.contains("Notes – Groceries") && $0.hasSuffix(".png") }, "\(saved)")
        XCTAssertEqual(asked.copied.count, 2)
        XCTAssertEqual(asked.played, [.shutter, .shutter])
        await app.shutdown()
    }

    func testACircledPartAndTheWholeScreenAreTakenFromTheDisplay() async throws {
        let app = try shooting()
        _ = try await app.takeShot(ShotWish(), circled: CGRect(x: 20, y: 20, width: 40, height: 30))
        _ = try await app.takeShot(ShotWish(.screen), circled: nil)
        XCTAssertEqual(asked.requests, [.display(CGPoint(x: 40, y: 35)), .display(pointer)])
        await app.shutdown()
    }

    func testWithNothingInFrontItIsTheDisplay() async throws {
        let app = try shooting()
        app.drawings.frontApp = { nil }
        _ = try await app.takeShot(ShotWish(), circled: nil)
        XCTAssertEqual(asked.requests, [.display(pointer)])
        await app.shutdown()
    }

    func testPasswordManagersStayOut() async throws {
        window.app = WispHandsCore.FrontApp(name: "1Password", bundleID: "com.1password.1password", window: "Vault", frame: nil)
        XCTAssertTrue(LeftOutApps.contains("com.1password.1password"))
        let app = try shooting()
        let news = try await app.takeShot(ShotWish(.screen), circled: nil)
        XCTAssertEqual(news, .says(AppState.wordsForKeptOut))
        XCTAssertTrue(asked.requests.isEmpty && asked.copied.isEmpty && saved.isEmpty)
        await app.shutdown()
    }

    func testTheSentenceDoesItWithoutClaude() async throws {
        let app = try shooting()
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Take a screenshot", pointer: pointer, isSpoken: true)), .done)
        try await eventually("it says so") { app.notice == AppState.wordsForShot }
        XCTAssertEqual(saved.count, 1)
        await app.shutdown()
    }

    func testTheNameSaysEachThingOnce() {
        XCTAssertEqual(AppState.title(of: ["Notes", "Notes"]), "Notes")
        XCTAssertEqual(AppState.title(of: ["", ""]), "Screenshot")
    }
}
