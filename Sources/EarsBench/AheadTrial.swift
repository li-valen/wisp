import CoreGraphics
import Foundation
import HeadStartCore
import WispCore

/// When the question to Claude would have gone out, by the rules of the head start and by the texts and times of a live trial.
struct AheadTrial {
    /// How long after the last word people let go of the keys.
    static let lingers = [0.2, 0.5, 1.0]
    /// Assumed: from asking for a picture of the screen to having it.
    static let look = 0.1
    /// From letting go to Apple's final text, as Wisp has measured it. For Parakeet it is what this trial has measured.
    static let appleWait = 0.275

    /// Whether it is told when the words have settled, or has to wait for them to rest as with Apple's.
    var usesSettled = true

    struct Result {
        /// The question went out so long after the last word. Later than the release if nothing went out early.
        let sentAt: Double
        let isEarly: Bool
        let inVain: Int
    }

    var folder: URL

    func run() throws {
        let lines = try String(contentsOf: folder.appending(path: "live.jsonl"), encoding: .utf8).split(separator: "\n")
        let runs = try lines.map { try JSONDecoder().decode(LiveRun.self, from: Data($0.utf8)) }
        let recordings = try Recording.all(in: folder, sentences: Sentences.all)
        print(Report.row(["", "let go after", "right early question", "asked after the last word", "in vain per question"]))
        for hearing in Set(runs.map(\.hearing)).sorted() {
            for linger in Self.lingers {
                let results = runs.filter { $0.hearing == hearing && $0.kind != "command" }.compactMap { run -> Result? in
                    let sound = recordings.first { $0.sentence.id == run.sentence && $0.voice == run.voice }?.sound
                    return sound.flatMap { play(run, sound: $0, linger: linger) }
                }
                let early = results.filter(\.isEarly).count
                print(Report.row([
                    hearing, "\(linger) s", "\(early) of \(results.count)", Report.milliseconds(Report.median(results.map(\.sentAt))),
                    String(format: "%.2f", Double(results.map(\.inVain).reduce(0, +)) / Double(max(results.count, 1))),
                ]))
            }
        }
    }

    private enum News { case event(HeadStartMachine.Event), looked(Int) }

    private func play(_ run: LiveRun, sound: [Float], linger: Double) -> Result? {
        guard let lastWord = run.said.last?.end, SpokenWords(run.final).count >= 4 else { return nil }
        let mark = ScreenMark(front: "1", displays: [], pointer: .zero, inputs: 0)
        let release = lastWord + linger, answered = release + (run.hearing == "Parakeet" ? run.wait : Self.appleWait)
        var news = events(of: run, sound: sound, until: release) + [(release, News.event(.released(mark)))]
        news.append((0, .event(.pressed(HoldStart(mark: mark, mayGuess: true)))))
        var machine = HeadStartMachine(settings: .standard)
        var sent: [(at: Double, words: SpokenWords)] = []
        var now = 0.0
        while true {
            news.sort { $0.0 < $1.0 }
            let alarm = machine.wakesAt(after: .seconds(now)).map(Stopwatch.seconds)
            let next = min(news.first?.0 ?? .infinity, alarm ?? .infinity)
            guard next < answered else { break }
            now = max(next, now) + 1e-6  // a moment written as a fraction can fall just short of itself
            let event: HeadStartMachine.Event
            if let first = news.first, first.0 <= next {
                news.removeFirst()
                switch first.1 {
                case .event(let one): event = one
                case .looked(let number): event = .looked(number, mark)
                }
            } else { event = .woke(mark) }
            let (after, effects) = machine.handling(event, at: .seconds(now))
            machine = after
            for effect in effects {
                if case .look(let number) = effect { news.append((now + Self.look, .looked(number))) }
                if case let .guess(_, words, _) = effect { sent.append((now, SpokenWords(words))) }
            }
        }
        let isRight = sent.last?.words == SpokenWords(run.final)
        return Result(
            sentAt: (isRight ? sent.last?.at ?? answered : answered) - lastWord, isEarly: isRight, inVain: sent.count - (isRight ? 1 : 0)
        )
    }

    /// The texts of the recognizer, and what the microphone tells about the voice.
    private func events(of run: LiveRun, sound: [Float], until release: Double) -> [(Double, News)] {
        let texts = run.texts.flatMap { text -> [(Double, News)] in
            // Parakeet stops reading again once the keys are up. Apple goes on until its final text.
            if text.at > release, run.hearing == "Parakeet" { return [] }
            return [(text.at, .event(.heard(text.text)))] + (usesSettled && text.isSettled == true ? [(text.at, .event(.settled))] : [])
        }
        let start = ContinuousClock.now
        var end = SpeechEnd()
        let quiet = sound + [Float](repeating: 0.0003, count: Int(2 * Recording.sampleRate))
        let voice = quiet.microphonePieces.enumerated().map { index, piece -> (Double, News) in
            let time = Double(index + 1) * 0.1, at = start + .seconds(time)
            let decibels = 20 * log10(Double(Mix.loudness(Array(piece))) + 1e-9)
            end = end.hearing(.init(level: min(max((decibels + 50) / 38, 0), 1), until: at), at: at)
            return (time, .event(.voice(quietSince: end.quiet(at: at).map { .seconds(time) - $0 })))
        }
        return texts + voice.filter { $0.0 < release }
    }
}
