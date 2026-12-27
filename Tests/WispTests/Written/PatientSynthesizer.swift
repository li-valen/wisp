import AVFoundation

/// Takes its time for each sentence, one after the other as a real voice does, and makes no sound.
final class PatientSynthesizer: AVSpeechSynthesizer, @unchecked Sendable {
    /// Called when the turn of a sentence comes.
    var onSpeak: (String) -> Void = { _ in }
    var length: TimeInterval = 0.6
    private var line: [AVSpeechUtterance] = []

    override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {}

    override func speak(_ utterance: AVSpeechUtterance) {
        line += [utterance]
        if line.count == 1 { begin() }
    }

    override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        line = []
        return true
    }

    private func begin() {
        guard let utterance = line.first else { return }
        onSpeak(utterance.speechString)
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { [weak self] in
            guard let self, line.first === utterance else { return }
            line.removeFirst()
            delegate?.speechSynthesizer?(self, didFinish: utterance)
            begin()
        }
    }
}
