import CoreGraphics
import ReflexMac
import WispHandsCore

/// What the person sees while Wisp plays by itself: a slip that says what it does, with a Stop button, and the companion in the corner of the window. HANDS.md,
/// section 12.
extension AppState {
    /// - Parameter window: In Quartz points.
    func reflexBegins(_ words: String, at window: CGRect?) {
        guard isActing else { return }  // it was stopped a moment ago
        drawings.screenChanges(.front)
        drawings.isReflexing = true
        drawings.workSlips.show(WorkSlip(words, buttons: [.init(name: "Stop") { [weak self] in self?.cancel() }]), for: .task)
        guard let window, let overlay, !drawings.isPenBusy else { return }
        // Nobody waits for the flight: the first click may be there before it. There it follows nothing.
        let edge = 26.0, corner = CGPoint(x: window.maxX - edge, y: window.minY + edge * 2)
        _ = overlay.fly(to: QuartzSpace.flipped(corner, mainHeight: TaskCamera.mainHeight), label: "", within: HandsTiming.flight / .seconds(1))
    }

    func reflexEnded() {
        drawings.isReflexing = false
        drawings.workSlips.show(nil, for: .task)
    }
}

extension Drawings {
    /// For live pictures, clicks and the page itself. Never clicks on a window of Wisp's own.
    var reflexes: any ReflexRunning {
        MacReflexes.running { [weak self] in
            self?.windowFrames.map { QuartzSpace.flipped($0, mainHeight: TaskCamera.mainHeight) } ?? []
        }
    }
}
