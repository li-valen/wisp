import Foundation
import WispCore

/// What goes on when an answer lets wait for itself. After a while the slip beside the ember says it, if there is more to say than that Claude thinks. It is only
/// written, never said, and only what is true: a page is read, a sharp picture is looked at, or the question went out once more.
@MainActor
final class LongWait {
    enum Work: String {
        case readingPage = "Reading the page"
        case lookingCloser = "Looking closer"
        case askingAgain = "Asking again"
    }

    /// Counted from letting go of the keys. Before that the ring around the ember is enough.
    static let patience: Duration = .milliseconds(2500)

    /// Puts it on the slip.
    var show: (Work) -> Void = { _ in }
    var clock: any Clock<Duration> = ContinuousClock()
    private var work: Work? { didSet { if isLong, let work, work != oldValue { show(work) } } }
    private var isLong = false
    private var waiting: Task<Void, Never>?

    /// A question goes out.
    /// - Parameter passed: Since the keys were let go.
    func begins(after passed: Duration, with first: Work?) {
        ends()
        work = first
        waiting = Task { [weak self, clock] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await clock.sleep(for: max(.zero, Self.patience - passed)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            isLong = true
            if let work { show(work) }
        }
    }

    /// Something else goes on now. Nil if it is nothing but thinking: what stands there stays then.
    func goesOn(with next: Work?) { if waiting != nil { work = next } }

    /// Something of the answer is here, or it is over.
    func ends() {
        waiting?.cancel()
        (waiting, isLong, work) = (nil, false, nil)
    }
}

extension AppState {
    func connectLongWait() {
        longWait.show = { [weak self] work in
            guard let self, phase == .thinking, !isActing, door.guest == nil, !drawings.isShowing else { return }
            speaker.paper.show(work: work.rawValue)
        }
    }

    /// The question is put together, and what belongs to it may have to be looked up first.
    func waitBegins(for question: String, marked: Traced) {
        guard door.guest == nil else { return }
        let passed = record.times.map { $0.start.duration(to: .now) } ?? .zero
        longWait.begins(after: passed, with: !marked.closeUps.isEmpty ? .lookingCloser : PageWords.wantsPage(question) ? .readingPage : nil)
    }
}
