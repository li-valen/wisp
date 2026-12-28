import AppKit
import QuartzCore

/// Time for whatever plays: a call for every frame while something moves, and one call later on. A test moves its own by hand.
@MainActor
protocol PlayerClock: AnyObject {
    /// In seconds, on the clock of the frames.
    var now: Double { get }
    /// Calls with the time at which the next frame will be seen, until `stop()`. Starting twice is the same as once.
    func start(on view: NSView?, _ onFrame: @escaping (Double) -> Void)
    func stop()
    /// Calls once after some seconds, unless the task is cancelled.
    func after(_ seconds: Double, _ act: @escaping @MainActor () -> Void) -> Task<Void, Never>
}

/// The clock of the display. There is one for all of Wisp, it only runs while something moves, and it never asks for more than 60 frames
/// a second, also on a display that could show 120.
@MainActor
final class DisplayClock: NSObject, PlayerClock {
    private static let usual: Float = 60
    /// On a Mac that is hot already. Ink still moves evenly then.
    private static let gentle: Float = 30

    private var link: CADisplayLink?
    private var onFrame: ((Double) -> Void)?

    var now: Double { CACurrentMediaTime() }

    func start(on view: NSView?, _ onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        guard link == nil else { return }
        // The link of a view follows it from display to display, and rests while nobody can see it.
        let link = view?.window.flatMap { _ in view?.displayLink(target: self, selector: #selector(tick)) }
            ?? NSScreen.main?.displayLink(target: self, selector: #selector(tick))
        let rate = Self.isHot ? Self.gentle : Self.usual
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        (link, onFrame) = (nil, nil)
    }

    func after(_ seconds: Double, _ act: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            if !Task.isCancelled { act() }
        }
    }

    @objc private func tick(_ link: CADisplayLink) { onFrame?(link.targetTimestamp) }

    private static var isHot: Bool { [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) }
}
