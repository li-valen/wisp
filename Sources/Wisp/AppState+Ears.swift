import HeadStartCore

extension AppState {
    /// The microphone and the language count from the next hold on, and the voice for short answers changes at once.
    func connectEars() {
        speaker.language = ears.chosenLanguage
        ears.follow($isShowingMore)
        ears.onChoice = { [weak self] in
            guard let self, speaker.language != ears.chosenLanguage else { return }
            speaker.language = ears.chosenLanguage
            speaker.prepare()
        }
    }

    /// The word lists of the head start are for the language that this hold is listened to in: "um" means nothing in English, and in German
    /// it is a word. Call it once the microphone is open.
    func followLanguage() {
        guard let code = dictation.language?.language.languageCode?.identifier, code != headStart.settings.language else { return }
        headStart.settings = HeadStartSettings(language: code)
    }
}
