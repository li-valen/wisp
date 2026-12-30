import SwiftUI

/// What is in sight every day: the last answer, the switches that change with the situation, and the way to what was kept.
struct EverydaySection: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            UpdateNotice(updates: state.updates)
            SwitchPair(place: .everyday, defaults: state.defaults)
            KeptRow(shelf: state.shelf, diary: state.diary)
            if let voice = state.speaker.natural { VoiceNotice(voice: voice) }
            if let model = state.ears.model { EarNotice(model: model) }
        }
    }
}
