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
    }

    func connectCaptions() {
        let captions = speaker.captions
        captions.isWanted = { [defaults] in Switch.captions.isOn(in: defaults) }
        captions.isShowing = { [drawings] in drawings.isShowing }
        captions.nextLine = { [drawings] in drawings.nextLine }
        captions.isInPanel = { [weak self] in self?.isInPanel($0) ?? false }
        drawings.onDraw = { [weak captions] in captions?.giveWay() }
        // One moment later, because these are announced before they have changed.
        let settings = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }
        drawings.objectWillChange.merge(with: settings).receive(on: DispatchQueue.main)
            .sink { [weak captions] in captions?.look() }
            .store(in: &captions.watching)
    }

    /// The answer stands in the panel once all of it is here, and what Wisp says by itself at once. More hides both.
    private func isInPanel(_ sentence: String) -> Bool {
        isPanelOpen && !isShowingMore && (lastReply.hasWords(of: sentence) || notice?.hasWords(of: sentence) == true)
    }

    /// "Captions off", "turn on the captions". Returns nil for a question to Claude: a video has captions, too, so what would change nothing is
    /// not for Wisp.
    func captionsAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let isOn = CaptionWords.wish(in: sentence.text) else { return nil }
        let changesNothing = Switch.captions.isOn(in: defaults) == isOn
        if changesNothing || sentence.isAboutScreen, CaptionWords.mayMeanAVideo(sentence.text) { return nil }
        defaults.set(isOn, forKey: Switch.captions.rawValue)
        speaker.hearing.lookAhead(isNew: true)  // what was found for the last answer may not be true any more
        if speaker.hearing.isPossible { return .says(isOn ? Reply.on : Reply.off) }
        return .says(isOn ? Reply.onLater : Reply.offLater)
    }
}
