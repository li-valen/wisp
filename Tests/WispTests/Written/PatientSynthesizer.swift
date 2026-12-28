import AVFoundation

/// Takes its time for each sentence, one after the other as a real voice does, and makes no sound.
final class PatientSynthesizer: AVSpeechSynthesizer, @unchecked Sendable {
    /// Called when the turn of a sentence comes.
    var onSpeak: (String) -> Void = { _ in }
    var length: TimeInterval = 0.6
    /// Whether it says where it is in a sentence.
    var tellsWords = false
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
        delegate?.speechSynthesizer?(self, didStart: utterance)
        if tellsWords { tellWords(of: utterance) }
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { [weak self] in
            guard let self, line.first === utterance else { return }
            line.removeFirst()
            delegate?.speechSynthesizer?(self, didFinish: utterance)
            begin()
        }
    }

    /// One after the other, all in the first half of the time.
    private func tellWords(of utterance: AVSpeechUtterance) {
        let words = (utterance.speechString as NSString).components(separatedBy: " ") as [NSString]
        var start = 0
        for (index, word) in words.enumerated() {
            let range = NSRange(location: start, length: word.length)
            start += word.length + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + length / 2 * Double(index) / Double(words.count)) { [weak self] in
                guard let self, line.first === utterance else { return }
                delegate?.speechSynthesizer?(self, willSpeakRangeOfSpeechString: range, utterance: utterance)
            }
        }
    }
}
