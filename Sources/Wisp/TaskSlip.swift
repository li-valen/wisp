import Foundation
import OSLog
import WispCore
import WispHandsCore

/// Puts what a task does on the slip under the menu bar, with Stop on it. It only listens: no step ever waits for it.
@MainActor
final class TaskSlip {
    struct Timing {
        /// A task that is over by then never shows a slip.
        var patience: Duration = .seconds(1)
        /// Which part of that is over when it looks what the slip should keep off. Reading a window takes some tenths of a second.
        var lookingAt = 0.6
        /// A line stands there for so long at least, or nobody could read any of several short steps.
        var pace: Duration = .milliseconds(500)
        /// How long it says what came of the task.
        var ending: Duration = .seconds(4)
        /// How often it looks whether somebody still reads that.
        var look: Duration = .milliseconds(300)
    }

    var timing = Timing()
    /// Called for a click on Stop.
    var onStop: () -> Void = {}
    /// Finds what can be used in the window in front, on the desktop. They may read there while the task is in another one. Nil if nobody can tell.
    var findControls: () async -> [CGRect]? = { nil }

    private let slips: WorkSlips
    private var news = WorkNews()
    private var outcome: HandsOutcome?
    /// What Wisp has typed, to know it again in a name.
    private var typed = TypedText()
    /// Until the slip comes, until the next line, or until the end has been read.
    private var timer: Task<Void, Never>?
    private var looking: Task<Void, Never>?
    private var isUp = false, isOn = false
    /// Whether a program of Claude's plays just now.
    private(set) var isPlaying = false
    private var changedAt: ContinuousClock.Instant?

    init(on slips: WorkSlips) { self.slips = slips }

    // MARK: - What happens

    /// The first step is about to be done.
    func begins() {
        takeDown()
        (news, outcome, isOn) = (WorkNews(), nil, true)
        after(timing.patience) { $0.putUp() }
        looking = Task { [weak self, timing, findControls] in
            // Sleeping only fails when the task is over.
            do { try await Task.sleep(for: timing.patience * timing.lookingAt) } catch { return }
            let controls = await findControls()
            if !Task.isCancelled { self?.slips.controls = controls }
        }
    }

    func approaches(_ command: HandCommand, _ aim: Aim) { change { $0.approaching(command, aim, hiding: typed) } }

    func note(_ event: HandsNews) {
        switch event {
        case let .began(command, aim):
            if let text = command.writes { typed = typed.adding(text) }
            change { $0.beginning(command, aim, hiding: typed) }
        case let .ended(hasWorked): change { $0.ending(hasWorked: hasWorked) }
        case .postponed: change { $0.postponing() }
        }
    }

    func looks(at turn: HandsTurn) {
        if turn.number > 1 { change { $0.looking(at: turn.look.list.app?.name, isReading: turn.hasOnlyRead) } }
    }

    /// A program of Claude's has the mouse, so they have to see at once how to stop it. Nil once that is over.
    func plays(_ words: String?) {
        isPlaying = isOn && words != nil
        guard isOn else { return }
        change { $0.playing(words) }
        guard words != nil else { return }
        timer?.cancel()
        (timer, changedAt) = (nil, nil)
        putUp()
    }

    /// For a yes, or until they pause.
    func waits(_ isWaiting: Bool) { change { $0.waiting(isWaiting) } }

    /// How the answer has ended, as far as it did by itself. The task is over a moment later.
    func comes(to outcome: HandsOutcome) { self.outcome = outcome }

    func ends(_ trace: TaskTrace) {
        guard isOn else { return }
        (isOn, isPlaying) = (false, false)
        // A guide goes on, whose Next is what they need now. Its next ring says what came of it.
        guard isUp, slips[.guide] == nil, let end = news.end(of: trace, by: outcome) else { return takeDown() }
        slips.show(WorkSlip(end.words, isDone: end.isDone, steps: news.steps, onClick: { [weak self] in self?.takeDown() }), for: .task)
        after(timing.ending) { $0.goesOnceRead() }
    }

    /// Nobody else may learn from it what was typed. For a lock, and when the conversation is forgotten.
    func forget() {
        typed = TypedText()
        if !isOn { takeDown() }
    }

    // MARK: - The slip

    private func change(_ change: (WorkNews) -> WorkNews) {
        guard isOn else { return }
        let next = change(news)
        guard next != news else { return }
        news = next
        if isUp, timer == nil { putUp() }
    }

    /// The newest line, unless the last one has only just come.
    private func putUp() {
        let now = ContinuousClock.now, words = news.line
        if let shown = slips[.task], shown.words != words, let changedAt, changedAt.duration(to: now) < timing.pace {
            return after(timing.pace - changedAt.duration(to: now)) { $0.putUp() }
        }
        if slips[.task]?.words != words { changedAt = now }
        isUp = true
        slips.show(WorkSlip(words, buttons: [.init(name: "Stop") { [weak self] in self?.onStop() }], steps: news.steps), for: .task)
    }

    private func goesOnceRead() {
        if slips.isPointedAt { after(timing.look) { $0.goesOnceRead() } } else { takeDown() }
    }

    private func takeDown() {
        timer?.cancel()
        looking?.cancel()
        (timer, looking, isUp, changedAt, slips.controls) = (nil, nil, false, nil, nil)
        if slips[.task] != nil { slips.show(nil, for: .task) }
    }

    private func after(_ time: Duration, _ act: @escaping @MainActor (TaskSlip) -> Void) {
        timer?.cancel()
        timer = Task { [weak self] in
            // Sleeping only fails when something newer took over, and it can end normally although the cancellation came first.
            do { try await Task.sleep(for: time) } catch { return }
            guard let self, !Task.isCancelled else { return }
            timer = nil
            act(self)
        }
    }
}

extension AppState {
    private static let slipLog = Logger(subsystem: "com.valen.wisp", category: "slip")

    func connectTaskSlip() {
        taskSlip.onStop = { [weak self] in self?.stopTask() }
        taskSlip.findControls = { [hands] in
            do {
                let height = TaskCamera.mainHeight
                return try await hands.controlsInFront().elements.map { QuartzSpace.flipped($0.frame, mainHeight: height) }
            } catch {
                if !(error is CancellationError) { Self.slipLog.error("The window in front could not be read: \(error.localizedDescription, privacy: .public)") }
                return nil
            }
        }
    }

    /// What the panel says during a task. The slip is not to be seen then, if the panel lies where it hangs.
    var wordsAtWork: String {
        if isAsking { return "Waiting for your answer." }
        return notice ?? drawings.workSlips[.task].map { $0.words + "." } ?? "Working. Press Esc twice to stop."
    }

    /// The same as Esc twice, at any moment of a task: also while it asks, waits, or rests because somebody talks.
    func stopTask() {
        guard isActing else { return }
        taskEnd = .button
        stoppedByThem()
    }
}
