import Combine
import CoreGraphics
import Foundation
import LiveWatch
import LiveWatchCore
import os
import WispCore
import WispHandsCore

/// Watches the screens while Wisp carries out a task: a picture is there the moment one is needed, a page that is still loading is waited
/// for, and a click lands on a thing that has moved. WATCH.md says how.
///
/// macOS shows its "currently sharing" sign for as long as this runs. So it begins with the first step of an answer and ends with the
/// task, and pictures of a question never come from here. With the switch off, and whenever it fails, `TaskCamera` takes the pictures.
@MainActor
final class TaskWatch {
    /// Whether Claude gets only what is new on a screen, over a connection that remembers the rest. That saves about 40% of the
    /// picture tokens. Off until a real Claude was seen to write the number of a part after its pixels, "40 20 s3": without the
    /// number, the click lands on another place of screen 1.
    private static let sendsParts = false
    /// Goes at the end of the system prompt.
    static let instructions = sendsParts ? "\n\n" + PicturePrompt.instructions : ""
    private static let log = Logger(subsystem: "com.valen.wisp", category: "live screen")
    /// Where the mouse is, in Quartz points. Needs no permission.
    private static let mouse: @Sendable () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }

    let eyes: LiveEyes
    /// Called when the person ends the recording in the menu bar, which is as good as Stop.
    var onEnd: () -> Void = {}
    /// Only while it watches: the switch counts at once.
    private var settings: AnyCancellable?

    init(feed: any LiveFeed, tools: HandsTools, camera: TaskCamera) {
        // A look for the next turn can begin before the screen has settled, so a frame has to be true at that very moment.
        let parts = LiveParts(feed: feed, tools: tools, oldest: .zero, pointer: Self.mouse)
        eyes = LiveEyes(parts: parts, camera: camera) { Hands.frames(of: camera.screens) }
        eyes.hasToHide = { await camera.hasToHide }
        eyes.onTrouble = { [weak self] problem in
            if problem == .endedByUser { self?.onEnd() }
            // About the capture, never about what is on the screen.
            Self.log.notice("The live picture has ended: \(String(describing: problem), privacy: .public)")
        }
    }

    /// Returns the number of the answer that begins, for `eyes.end`.
    func begin(remembersTurns: Bool) -> Int { eyes.begin(memory: Self.sendsParts && remembersTurns ? .kept : .forgotten) }

    /// The first step is about to be done. Nobody waits for this.
    func start(asLongAs isWanted: @escaping @MainActor () -> Bool) {
        guard isWanted() else { return }
        eyes.watch()
        // Posted on whatever thread has changed a setting.
        settings = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).sink { [weak self] _ in
            Task { @MainActor in if !isWanted() { self?.stop() } }
        }
    }

    /// Nothing is watched from here on. A task that still runs goes on with single pictures.
    func stop() {
        settings = nil
        eyes.stop()
    }
}

extension Camera {
    /// The displays of this Mac as `LiveScreen` sees them, in the size in which Claude gets them.
    static func liveScreen() -> any LiveFeed {
        LiveScreen(pictureSize: { width, height in
            let size = ScreenCapture.pictureSize(for: PixelSize(width: width, height: height))
            return (size.width, size.height)
        })
    }
}
