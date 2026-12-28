import AppKit
import WispCore

/// How whatever goes on is stopped, and what is said when something fails.
extension AppState {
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
        if isActing { stoppedLog = hands.log }  // before it is the person's again
        windDown(keepsMarks: keepsMarks)
        door.leave()
    }

    /// Takes away what an answer that was stopped has left. Nobody waits any more for the steps of one of its boards either, unless it is a guest who asks
    /// something now.
    func windDown(keepsMarks: Bool) {
        if !door.isBeginning { stepsTask?.cancel() }
        (isActing, copyWhenDone) = (false, nil)
        if notice != nil, !door.isBeginning { notice = nil }
        keepInterruptedReply()
        record.waitIsOver()
        speaker.stop()
        drawings.stop(keepsMarks: keepsMarks, isForGuest: door.isBeginning)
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
        drawings.stop()
        overlay?.returnHome()
        shownProblem = problem
        typed.failed()
        phase = .failed(problem.message)
        Announcer.announce(problem.message)
        sayIfHidden(problem.message)
    }
}
