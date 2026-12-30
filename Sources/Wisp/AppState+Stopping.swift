import AppKit
import WispCore
import os

/// How whatever goes on is stopped, and what is said when something fails.
extension AppState {
    /// What has ended a task before its time, for the log. Never a word of what was said.
    enum TaskEnd: String { case words = "words that were said", keys = "a question with the keys", button = "the button", escape = "Escape", lock = "a lock", other = "a new question or something else that they did" }
    private static let taskLog = Logger(subsystem: "com.valen.wisp", category: "task")

    /// Call it before `isActing` is over.
    func logTaskEnd() {
        if isActing { Self.taskLog.notice("A task\(self.taskSlip.isPlaying ? " and its program" : "", privacy: .public) was stopped by \(self.taskEnd.rawValue, privacy: .public)") }
        taskEnd = .other
    }

    func stopEverything(keepsMarks: Bool = false) {
        endPress()
        dropHeadStart()
        dictation.cancel()
        stopReply(keepsMarks: keepsMarks)
    }

    func stopReply(keepsMarks: Bool = false) {
        [replyTask, paused?.work].forEach { $0?.cancel() }  // which lets go of every key and button before it returns
        (replyTask, paused, commandAtWork) = (nil, nil, nil)
        headStart.stopAnswer()
        logTaskEnd()
        if isActing { stoppedLog = hands.log }  // before it is the person's again
        windDown(keepsMarks: keepsMarks)
        door.leave()
    }

    /// Takes away what an answer that was stopped has left. Nobody waits any more for the steps of one of its boards either, unless it is a guest who asks
    /// something now, or stops what they have asked for.
    func windDown(keepsMarks: Bool) {
        let isForGuest = door.isBeginning || door.isStopping
        if !isForGuest { stepsTask?.cancel() }
        inkTask?.cancel()
        longWait.ends()
        (isActing, copyWhenDone, endNote) = (false, nil, nil)
        let isTheirs = door.isStopping && notice == door.current?.noticeBefore  // what the person was told before, or meanwhile
        if notice != nil, !door.isBeginning, !isTheirs { notice = nil }
        keepInterruptedReply()
        record.waitIsOver()
        speaker.stop()
        drawings.stop(keepsMarks: keepsMarks, isForGuest: isForGuest)
        trail.fade()
        overlay?.returnHome()
    }

    func fail(_ message: String) {
        fail(Problem(message))
    }

    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    func fail(_ problem: Problem) {
        ownRecord.failed(problem.troubleName)  // the panel shows it, whoever has asked
        headStart.stopAnswer()  // and not the hold: the keys may be down for the next question already
        paused?.work.cancel()
        paused = nil
        speaker.stop()
        isActing = false
        drawings.stop(isForGuest: door.guest != nil)
        overlay?.returnHome()
        shownProblem = problem
        typed.failed()
        phase = .failed(problem.message)
        Announcer.announce(problem.message)
        sayIfHidden(problem.message)
    }
}
