import os
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The pictures between two looks at the screen. All of them are blank here.
@MainActor
final class TaskCameraTests: XCTestCase {
    private var pointer = CGPoint(x: 5, y: 5)
    private var frames = [CGRect(x: 0, y: 0, width: 100, height: 80), CGRect(x: 100, y: 0, width: 100, height: 80)]
    private var hidesWisp = true
    private var searches = 0

    private func camera() -> Camera {
        let picture = SyntheticScreen.blank(PixelSize(width: 100, height: 80))
        return Camera(find: { [unowned self] in
            searches += 1
            return frames.map { frame in
                Shot(displayFrame: frame, hidesWisp: hidesWisp, take: { picture }, takeWindow: { $0 == 77 ? picture : nil })
            }
        }, displayFrames: { [unowned self] in frames }, pointer: { [unowned self] in pointer })
    }

    func testAScreenKeepsItsNumberWhereverThePointerGoes() async throws {
        let camera = camera(), taskCamera = TaskCamera(camera: camera)
        let first = taskCamera.begin(with: try await camera.capture())
        XCTAssertEqual(first.map(\.screen.number), [1, 2])
        pointer = CGPoint(x: 150, y: 5)
        let later = try await taskCamera.pictures(of: 1)
        XCTAssertEqual(later.map(\.screen), [first[0].screen])
        XCTAssertEqual(later.map(\.label), ["Screen 1 of 2"])
        let all = try await taskCamera.pictures(of: nil)
        XCTAssertEqual(all.map(\.label), ["Screen 1 of 2", "Screen 2 of 2, with the mouse pointer on it"])
        let none = try await taskCamera.pictures(of: 3)
        XCTAssertEqual(none.count, 0)
    }

    /// The person has something else in front. The pixels of that picture mean what they always do.
    func testAPictureOfOneWindowHasTheNumberAndSizeOfItsScreen() async throws {
        let camera = camera(), taskCamera = TaskCamera(camera: camera)
        let first = taskCamera.begin(with: try await camera.capture())
        let only = try await taskCamera.pictures(of: 1, only: 77)
        XCTAssertEqual(only.map(\.screen), [first[0].screen])
        XCTAssertEqual(only.map(\.label), ["Screen 1 of 2, only the window you work in, the rest is left out"])
        let gone = try await taskCamera.pictures(of: 1, only: 78), nowhere = try await taskCamera.pictures(of: 3, only: 77)
        XCTAssertEqual([gone.count, nowhere.count], [0, 0], "never the whole screen instead")
    }

    /// It outlives the answer, and the pictures must not.
    func testItKeepsNoPicture() async throws {
        let camera = camera(), taskCamera = TaskCamera(camera: camera)
        let taken = try await camera.capture()
        XCTAssertFalse(taskCamera.begin(with: taken).contains { $0.jpeg.isEmpty })
        let later = try await taskCamera.pictures(of: 2)
        XCTAssertTrue(taskCamera.screens.allSatisfy(\.image.jpeg.isEmpty))
        XCTAssertEqual(taskCamera.screens(with: later).map(\.image.jpeg.isEmpty), [true, false], "Only what was taken now is looked at")
    }

    /// Looking for the displays takes longer than a picture, so a task does it once, unless something has changed.
    func testTheDisplaysAreLookedForOncePerTask() async throws {
        let camera = camera(), taskCamera = TaskCamera(camera: camera)
        _ = taskCamera.begin(with: try await camera.capture())
        searches = 0
        taskCamera.getReady()
        for _ in 0..<3 { _ = try await taskCamera.pictures(of: 1) }
        XCTAssertEqual(searches, 1)
        frames.reverse()
        _ = try await taskCamera.pictures(of: 1)
        XCTAssertEqual(searches, 2, "the displays have changed places")
        hidesWisp = false
        _ = taskCamera.begin(with: try await camera.capture())
        searches = 0
        for _ in 0..<2 { _ = try await taskCamera.pictures(of: 1) }
        XCTAssertGreaterThan(searches, 2, "Wisp's own windows would be in the picture")
    }

    /// They open their password manager in the middle of a task.
    func testAnAppThatIsLeftOutAndOpensLaterIsLookedFor() async throws {
        let open = OSAllocatedUnfairLock(initialState: Set<Int32>()), picture = SyntheticScreen.blank(PixelSize(width: 100, height: 80))
        let camera = Camera(find: { [unowned self] in
            searches += 1
            let hidden = open.withLock { $0 }
            return frames.map { Shot(displayFrame: $0, hidesWisp: true, hiddenProcesses: hidden, take: { picture }) }
        }, displayFrames: { [unowned self] in frames }, pointer: { .zero }, leftOut: { open.withLock { $0 } })
        let taskCamera = TaskCamera(camera: camera)
        _ = taskCamera.begin(with: try await camera.capture())
        _ = try await taskCamera.pictures(of: 1)
        searches = 0
        open.withLock { $0 = [42] }
        for _ in 0..<3 { _ = try await taskCamera.pictures(of: 1) }
        XCTAssertEqual(searches, 1, "once, and then it is known")
        let mayBeLive = await !taskCamera.hasToHide
        XCTAssertFalse(mayBeLive)
        open.withLock { $0 = [] }
        _ = try await taskCamera.pictures(of: 1)
        XCTAssertEqual(searches, 1)
    }

    func testWindowsOfPasswordManagersAreFoundOnEveryLayer() {
        let windows: [[String: Any]] = [(7, 0), (8, 0), (9, 1000), (9, 0)].map { [kCGWindowOwnerPID as String: Int32($0.0), kCGWindowLayer as String: $0.1] }
        let ids: [Int32: String] = [7: "com.apple.Notes", 9: "com.apple.SecurityAgent"]
        XCTAssertEqual(LeftOutWindows.processes(in: windows) { ids[$0] }, [9])
    }

    func testAScreenThatWasUnpluggedIsNotReplacedByAnother() async throws {
        let camera = camera(), taskCamera = TaskCamera(camera: camera)
        _ = taskCamera.begin(with: try await camera.capture())
        frames = [frames[0]]
        do {
            _ = try await taskCamera.pictures(of: 2)
            XCTFail("The numbers that Claude knows are wrong now")
        } catch { XCTAssertEqual(error as? ScreenCaptureError, .noDisplay) }
    }
}
