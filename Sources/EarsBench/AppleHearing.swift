import AVFoundation
import Speech

enum AppleError: Error { case notAllowed, notInstalled, badFormat }

/// What Wisp uses today. Only runs where the person has allowed speech recognition for the app that this is started from. Never asks.
struct AppleHearing: Hearing {
    let name = "Apple"

    static var isAllowed: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

    func hear(_ sound: [Float], isPaced: Bool, expecting words: [String]) async throws -> Heard {
        guard Self.isAllowed, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.supportsOnDeviceRecognition else {
            throw AppleError.notAllowed
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        (request.taskHint, request.addsPunctuation, request.requiresOnDeviceRecognition) = (.dictation, true, true)
        request.contextualStrings = words
        recognizer.queue = OperationQueue()
        let watch = Stopwatch()
        let (news, feed) = AsyncThrowingStream<(Heard.Text, Bool), Error>.makeStream()
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result { feed.yield((.init(at: watch.seconds, text: result.bestTranscription.formattedString), result.isFinal)) }
            if error != nil || result?.isFinal == true { feed.finish(throwing: error) }
        }
        defer { task.cancel() }
        let length = Double(sound.count) / Recording.sampleRate
        let feeding = Task {
            try await feedPieces(of: sound, isPaced: isPaced, watch: watch) { request.append($0) }
            request.endAudio()
        }
        var texts: [Heard.Text] = []
        do { for try await (text, _) in news { texts.append(text) } } catch { if texts.isEmpty { return Heard(soFar: [], final: "", wait: 0) } }
        try await feeding.value
        let last = texts.last
        return Heard(soFar: texts.dropLast(), final: last?.text ?? "", wait: max((last?.at ?? length) - length, 0))
    }
}

/// Hands the sound over in pieces, at the speed of a microphone if that is wanted.
func feedPieces(
    of sound: [Float], isPaced: Bool, watch: Stopwatch, format: AVAudioFormat? = nil, _ take: (AVAudioPCMBuffer) -> Void
) async throws {
    guard let float = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Recording.sampleRate, channels: 1, interleaved: false) else {
        throw AppleError.badFormat
    }
    let target = format ?? float
    var time = 0.0
    for piece in sound.microphonePieces {
        time += Double(piece.count) / Recording.sampleRate
        if isPaced { try await watch.wait(until: time) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(piece.count)) else { throw AppleError.badFormat }
        buffer.frameLength = AVAudioFrameCount(piece.count)
        for (index, sample) in piece.enumerated() {
            if let channel = buffer.floatChannelData { channel[0][index] = sample }
            if let channel = buffer.int16ChannelData { channel[0][index] = Int16(max(-1, min(1, sample)) * 32767) }
        }
        take(buffer)
    }
}
