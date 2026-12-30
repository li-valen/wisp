import CoreGraphics
import ReflexCore
import ReflexMac
import WispHandsCore

/// What the person sees while Wisp plays by itself: a slip that says what it does, with a Stop button, and the companion in the corner of the window. HANDS.md,
/// section 12.
extension AppState {
    /// - Parameter window: In Quartz points.
    func reflexBegins(_ words: String, at window: CGRect?) {
        guard isActing else { return }  // it was stopped a moment ago
        drawings.screenChanges(.front)
        guide.end()  // also if it was for a step of that: nothing is as it was after a program
        taskSlip.plays(words)
        guard let window, let overlay, !drawings.isPenBusy else { return }
        // Nobody waits for the flight: the first click may be there before it. There it follows nothing.
        let edge = 26.0, corner = CGPoint(x: window.maxX - edge, y: window.minY + edge * 2)
        _ = overlay.fly(to: QuartzSpace.flipped(corner, mainHeight: TaskCamera.mainHeight), label: "", within: HandsTiming.flight / .seconds(1))
    }

    func reflexEnded() { taskSlip.plays(nil) }
}

extension Drawings {
    /// For live pictures, clicks and the page itself. Never clicks on the slip with the Stop button.
    func reflexes(shelf: any SolverKeeping, engines: any EngineOpening) -> any ReflexRunning {
        MacReflexes.running(shelf: shelf, engines: engines) { [weak self] in
            self?.framesThatStop.map { QuartzSpace.flipped($0, mainHeight: TaskCamera.mainHeight) } ?? []
        }
    }
}
