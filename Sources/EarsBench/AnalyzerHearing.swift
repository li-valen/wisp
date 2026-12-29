import AVFoundation
import Speech

/// The recognizers that came with macOS 26 and need no permission for sound from a file. `dictation` has the models that the keyboard dictation and
/// `SFSpeechRecognizer` use on the Mac, so it stands in for that one where it is not allowed. `new` is Apple's newer model, which no older macOS has.
@available(macOS 26, *)
struct AnalyzerHearing: Hearing {
    enum Model: Sendable { case dictation, new }

    let model: Model
    let name: String
    private let locale = Locale(identifier: "en_US")

    /// Never fetches anything: a model that is not on this Mac is left out.
    static func isInstalled(_ model: Model) async -> Bool {
        let locales = switch model {
        case .dictation: await DictationTranscriber.installedLocales
        case .new: await SpeechTranscriber.installedLocales
        }
        return locales.contains { $0.identifier == "en_US" }
    }

    func hear(_ sound: [Float], isPaced: Bool, expecting words: [String]) async throws -> Heard {
        switch model {
        case .dictation:
            let module = DictationTranscriber(
                locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: []
            )
            return try await hear(sound, isPaced: isPaced, expecting: words, with: module) { watch in
                try await Self.collect(module.results, watch) { (String($0.text.characters), $0.isFinal) }
            }
        case .new:
            let module = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []
            )
            return try await hear(sound, isPaced: isPaced, expecting: words, with: module) { watch in
                try await Self.collect(module.results, watch) { (String($0.text.characters), $0.isFinal) }
            }
        }
    }

    private func hear(
        _ sound: [Float], isPaced: Bool, expecting words: [String], with module: any SpeechModule,
        collecting: @escaping @Sendable (Stopwatch) async throws -> [Heard.Text]
    ) async throws -> Heard {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]), format.sampleRate == Recording.sampleRate else {
            throw AppleError.badFormat
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        let context = AnalysisContext()
        context.contextualStrings = [.general: words]
        try await analyzer.setContext(context)
        try await analyzer.prepareToAnalyze(in: format)
        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let watch = Stopwatch()
        let results = Task { try await collecting(watch) }
        try await analyzer.start(inputSequence: input)
        try await feedPieces(of: sound, isPaced: isPaced, watch: watch, format: format) { feed.yield(AnalyzerInput(buffer: $0)) }
        feed.finish()
        let length = isPaced ? Double(sound.count) / Recording.sampleRate : 0
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let texts = try await results.value
        return Heard(soFar: Array(texts.dropLast()), final: texts.last?.text ?? "", wait: max((texts.last?.at ?? length) - length, 0))
    }

    /// Each result stands for a stretch of the sound. The final ones stay, and the last one can still change.
    private static func collect<Results: AsyncSequence & Sendable>(
        _ results: Results, _ watch: Stopwatch, _ read: (Results.Element) -> (text: String, isFinal: Bool)
    ) async throws -> [Heard.Text] {
        var (settled, texts) = ("", [Heard.Text]())
        for try await result in results {
            let (text, isFinal) = read(result)
            texts.append(.init(at: watch.seconds, text: settled + text))
            if isFinal { settled += text }
        }
        return texts
    }
}
