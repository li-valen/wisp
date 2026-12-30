import AVFoundation
import Speech
import WispCore
import WispEars

/// What dictation needs from the Mac. Tests and the speed bench put stand-ins here.
@MainActor
protocol Ears {
    /// Throws whatever is missing for dictation. Never prompts.
    func check() throws
    /// Starts recognizing one stretch of speech. Call `check()` first.
    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition
    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone
    /// Takes Wisp's own voice out of whatever microphone is opened from now on. Nil for all of the sound.
    func takesOut(_ voice: OwnVoice?)
    /// Counts from the next time on. What is being listened to goes on as it began.
    func use(_ choice: EarChoice)
    /// The one that `recognize` listened for last, or nil if nobody knows.
    var language: Locale? { get }
    /// Whether speech in that language stays on this Mac. Can take some 10 ms the first time.
    func way() -> SpeechWay?
    /// The person may have got the language for this Mac meanwhile.
    func lookAgain()
    /// What may well be said the next time, although it is seldom said.
    func expect(_ words: [String])
    /// What Wisp hears with by itself, once it is there. Nil if only macOS hears.
    var model: EarModel? { get }
    /// Whether it says by itself when the words have settled. Its text can stand for a while although more was said, so whoever has to know whether a word
    /// is the last one waits for that, and not for a time.
    var tellsSettled: Bool { get }
}

/// News from the recognizer.
struct Heard {
    var text: String?
    var isFinal = false
    /// The text is all that was said in this hold, and not only what came after the last pause, so it takes the place of every text before.
    var isAll = false
    /// The words have not changed for a while, so they may well be all. Only a recognizer that knows says so.
    var isSettled = false
    /// How sure the recognizer is of the text, from 0 to 1. Nil if it does not say.
    var certainty: Double?
    /// A pause came after this text, so the next text may start over.
    var endsStretch = false
    var error: Error?
}

protocol Recognition: Sendable {
    var format: AVAudioFormat { get }
    /// If not, the sound goes to Apple first, and how long its text takes depends on the network.
    var isOnDevice: Bool { get }
    /// Whether the final text comes right after the last sound. Then nothing else counts, however long the text has rested.
    var isQuickInTheEnd: Bool { get }
    func append(_ buffer: AVAudioPCMBuffer)
    /// No more sound will come. The recognizer answers with its final text.
    func endAudio()
    func cancel()
}

extension Recognition {
    var isQuickInTheEnd: Bool { false }
}

protocol Microphone: AnyObject {
    func start()
    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void)
}

extension MicrophoneFeed: Microphone {}

// MARK: - The Mac's own

@MainActor
final class SystemEars: Ears {
    private var recognizer: SFSpeechRecognizer?
    private var choice = EarChoice()
    private var expected: [String] = []
    private var ownVoice: OwnVoice?
    private let microphones: Microphones
    private let makeSource: @Sendable () -> any SoundSource
    let model: EarModel?
    private var pick: MicrophonePick { MicrophonePick(chosen: choice.microphone?.id, microphones: microphones) }

    /// - Parameter model: Nil in tests, so that none of them can ever fetch it.
    nonisolated init(
        microphones: Microphones = .mac, makeSource: @escaping @Sendable () -> any SoundSource = { EngineSource() }, model: EarModel? = nil
    ) {
        (self.microphones, self.makeSource, self.model) = (microphones, makeSource, model)
    }

    func use(_ choice: EarChoice) {
        if choice.language != self.choice.language { recognizer = nil }
        self.choice = choice
        model?.want(!choice.hearsWithMac)
        model?.listens(forEnglish: Self.isEnglish(choice.language))
    }

    /// Without a choice the first of the user's languages counts.
    nonisolated static func isEnglish(_ chosen: String?, preferred: [String] = Locale.preferredLanguages) -> Bool {
        guard let language = chosen ?? preferred.first else { return false }
        return Locale(identifier: language).language.languageCode == .english
    }

    /// The language to read with Wisp's own model, if it is ready and knows the one that is listened for.
    private var ownLanguage: String? {
        guard let model, model.canHear, let code = recognizer?.locale.language.languageCode?.identifier else { return nil }
        return Parakeet.languages.contains(code) ? code : nil
    }

    func expect(_ words: [String]) { expected = words }
    func takesOut(_ voice: OwnVoice?) { ownVoice = voice }

    var language: Locale? { recognizer?.locale }

    var tellsSettled: Bool { ownLanguage != nil }

    func way() -> SpeechWay? {
        recognizer = recognizer ?? Self.makeRecognizer(for: choice.language)
        guard let recognizer else { return .notAtAll }
        if ownLanguage != nil { return .onThisMac(recognizer.locale) }
        return recognizer.supportsOnDeviceRecognition ? .onThisMac(recognizer.locale) : .throughApple(recognizer.locale)
    }

    func lookAgain() {
        if recognizer?.supportsOnDeviceRecognition != true { recognizer = nil }
    }

    func check() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw DictationError.microphoneNotAllowed
        }
        guard pick.find() != nil else { throw DictationError.noMicrophone }
        recognizer = recognizer ?? Self.makeRecognizer(for: choice.language)
        if ownLanguage != nil { return }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw DictationError.speechNotAllowed }
        guard let recognizer, recognizer.supportsOnDeviceRecognition || recognizer.isAvailable else {
            throw DictationError.recognizerUnavailable
        }
    }

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        guard let recognizer else { throw DictationError.recognizerUnavailable }
        if let ownLanguage, let model {
            return OwnRecognition(model: model, language: ownLanguage, expecting: model.hasSecond ? [] : Self.english(expected, in: recognizer.locale), onHeard: onHeard) { [weak self] in
                // The panel has promised that this hold stays here.
                guard recognizer.supportsOnDeviceRecognition else { throw DictationError.recognizerUnavailable }
                return try self?.recognizeWithMac(recognizer, onHeard)
            }
        }
        return try recognizeWithMac(recognizer, onHeard)
    }

    private func recognizeWithMac(_ recognizer: SFSpeechRecognizer, _ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        // Asking for it without leave ends the app.
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw DictationError.speechNotAllowed }
        return AppleRecognition(recognizer: recognizer, expecting: Self.english(expected, in: recognizer.locale), onHeard: onHeard)
    }

    /// The expected words are English, and in another language they would only be in the way.
    private static func english(_ words: [String], in locale: Locale) -> [String] { locale.language.languageCode == .english ? words : [] }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        MicrophoneFeed(format: format, pick: pick, makeSource: makeSource, ownVoice: ownVoice, onAudio: onAudio, onSound: onSound, onLive: onLive)
    }

    /// Takes the chosen language, or the first of the user's languages that macOS can recognize, on this Mac if possible. A recognizer for
    /// another language is never a substitute: it would turn every question into nonsense.
    private static func makeRecognizer(for chosen: String?) -> SFSpeechRecognizer? {
        if let chosen { return ListeningLanguage.offeredByMac().first { $0.id == chosen }.flatMap { recognizer(forOneOf: $0.locales) } }
        return SpokenLanguage.recognitionLocales(preferred: Locale.preferredLanguages, current: .current).lazy
            .compactMap(recognizer(forOneOf:))
            .first
    }

    nonisolated static func recognizer(forOneOf locales: [Locale]) -> SFSpeechRecognizer? {
        let options = locales.compactMap { locale in
            SFSpeechRecognizer(locale: locale).flatMap { SpokenLanguage.isSameLanguage($0.locale, locale) ? $0 : nil }
        }
        return options.first(where: \.supportsOnDeviceRecognition) ?? options.first
    }
}

private final class AppleRecognition: Recognition, @unchecked Sendable {
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private let recognizer: SFSpeechRecognizer  // another language may be chosen while the last words are still on their way
    private let task: SFSpeechRecognitionTask

    @MainActor
    init(recognizer: SFSpeechRecognizer, expecting words: [String], onHeard: @escaping @MainActor (Heard) -> Void) {
        self.recognizer = recognizer
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = words
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        // The recognizer calls back on the main queue unless told otherwise.
        task = recognizer.recognitionTask(with: request) { result, error in
            onHeard(Heard(
                text: result?.bestTranscription.formattedString, isFinal: result?.isFinal ?? false,
                endsStretch: result?.speechRecognitionMetadata != nil, error: error
            ))
        }
    }

    var format: AVAudioFormat { request.nativeAudioFormat }

    var isOnDevice: Bool { request.requiresOnDeviceRecognition }

    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

    func endAudio() { request.endAudio() }

    func cancel() { task.cancel() }
}
