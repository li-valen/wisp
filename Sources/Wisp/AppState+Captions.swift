import Combine
import Foundation
import WispCore

/// The words beside the ember while Wisp says them, see `Captions`.
extension AppState {
    private enum Reply {
        static let on = "Okay, captions are on."
        static let off = "Okay, no captions."
        /// Nobody can hear Wisp now, so every sentence is written anyway.
        static let onLater = "Okay, captions as soon as I talk again."
        static let offLater = "Okay, no captions once I talk again."
        static let onWhenBack = "Okay, captions once I'm back."
    }

    func connectCaptions() {
        let captions = speaker.captions
        // Hidden, Wisp can be heard. What nobody could hear is written all the same.
        captions.isWanted = { [weak self, defaults] in self?.isHidden == false && Switch.captions.isOn(in: defaults) }
        captions.isShowing = { [drawings] in drawings.isShowing }
        captions.nextLine = { [drawings] in drawings.nextLine }
        captions.now = { [drawings] in drawings.now() }
        drawings.hasNewCaption = { [weak captions] in captions?.hasJustComeUp == true }
        captions.isInPanel = { [weak self] in self?.isInPanel($0) ?? false }
        drawings.willShow = { [weak self, weak captions] in
            captions?.giveWay()
            self?.endedTaskMakesWay()
        }
        // One moment later, because these are announced before they have changed. More can take the place of the answer in the panel.
        let settings = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }
        // Marks go out of sight with their window.
        let others = $isShowingMore.map { _ in }.merge(with: drawings.keeper.$hidden.map { _ in })
        drawings.objectWillChange.merge(with: settings, others).receive(on: DispatchQueue.main)
            .sink { [weak captions] in captions?.look() }
            .store(in: &captions.watching)
    }

    /// What Wisp says by itself stands in the first line of the panel, also during a task. An answer is there at the end, once all of it is here.
    private func isInPanel(_ sentence: String) -> Bool {
        guard isPanelOpen else { return false }
        return notice?.hasWords(of: sentence) == true || (isReplyInSight && lastReply.hasWords(of: sentence))
    }

    /// Not behind More, and not while the panel is as high as the screen, because then its end has to be scrolled to. A long answer scrolls by
    /// itself.
    private var isReplyInSight: Bool {
        guard !isShowingMore, lastReply.count <= Self.lettersInPanel, let panel = drawings.panelFrame() else { return false }
        return drawings.displays().contains { $0.frame.intersects(panel) && panel.minY > $0.visibleFrame.minY + PanelPlace.margin + 1 }
    }

    /// What fits into `AnswerText.Cut.height` for certain.
    private static let lettersInPanel = 380

    /// "Captions off", "turn on the captions". Returns nil for a question to Claude: a video has captions, too, so what would change nothing is
    /// not for Wisp.
    func captionsAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let isOn = CaptionWords.wish(in: sentence.text) else { return nil }
        let changesNothing = Switch.captions.isOn(in: defaults) == isOn
        if changesNothing || sentence.isAboutScreen, CaptionWords.mayMeanAVideo(sentence.text) { return nil }
        defaults.set(isOn, forKey: Switch.captions.rawValue)
        speaker.hearing.lookAhead(isNew: true)  // what was found for the last answer may not be true any more
        if isOn, isHidden { return .says(Reply.onWhenBack) }
        if speaker.hearing.isPossible { return .says(isOn ? Reply.on : Reply.off) }
        return .says(isOn ? Reply.onLater : Reply.offLater)
    }
}
