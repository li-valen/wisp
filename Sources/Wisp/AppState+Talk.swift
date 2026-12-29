import Foundation
import WispCore

/// Talking without holding the keys: a click on the microphone in the panel begins it, and the next click, Return or the talk shortcut
/// asks. Escape, a lock, sleep, closing the panel and some minutes without a word drop it. Everything else is as in a hold, the head start as well.
extension AppState {
    static let wordsForForgottenTalk = "Nobody has said anything for a while, so I stopped listening."

    /// Whether a click has opened the microphone.
    var isTalking: Bool { press?.way == .click }

    /// - Parameter isMouse: Not for VoiceOver, which presses without the mouse.
    func clickMicrophone(withMouse isMouse: Bool = true) {
        if isTalking {
            if isMouse { early.noteOwnClick() }
            endTalk()
        } else {
            typed.callCursor()  // so that Return and Escape come here
            beginListening(by: .click)
            if isTalking { watchForgottenTalk() }
        }
    }

    /// They may have walked away with the microphone on. It is dropped and not asked, because nobody has said that it was all.
    private func watchForgottenTalk() {
        handsFree.wordAt = .now
        handsFree.forgotten?.cancel()
        handsFree.forgotten = Task { [weak self, startedAt = press?.startedAt] in
            while let self, isTalking, press?.startedAt == startedAt {
                let end = handsFree.wordAt + handsFree.timing.forgotten
                if end <= .now {
                    dropTalk()
                    return showNews(Self.wordsForForgottenTalk)
                }
                do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
            }
        }
    }

    /// There are other words than before. What a recognizer writes about a silent room does not count.
    func notesWord() { if dictation.certainty ?? 1 >= SpokenProof.certain { handsFree.wordAt = .now } }

    /// Asks what was said since the click. False if nobody talks that way.
    @discardableResult
    func endTalk() -> Bool {
        guard isTalking, let press else { return false }
        // Sooner than this it is the second half of a double click.
        if press.startedAt.duration(to: .now) >= Timing.shortestQuestion { finishListening() }
        return true
    }

    /// Throws away what was said since the click. False if nobody talks that way.
    @discardableResult
    func dropTalk() -> Bool {
        guard isTalking else { return false }
        abandonListening()
        return true
    }
}
