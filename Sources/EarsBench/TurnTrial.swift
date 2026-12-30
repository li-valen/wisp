import Foundation
import WispCore

/// When a question would have gone out without a key, by the texts and times of a live trial: how long after the last word, and whether a sentence was cut.
struct TurnTrial {
    private static let step = 0.05
    let folder: URL

    func run() throws {
        let runs = try String(contentsOf: folder.appending(path: "live.jsonl"), encoding: .utf8).split(separator: "\n").map { try JSONDecoder().decode(LiveRun.self, from: Data($0.utf8)) }
            .filter { $0.hearing == "Parakeet" }
        let recordings = try Recording.all(in: folder, sentences: Sentences.all)
        var slow = SpokenTurn.Pace()
        (slow.quiet, slow.onceAsked, slow.behindCommand) = (.milliseconds(1200), .milliseconds(900), .milliseconds(600))
        var waiting = SpokenTurn.Pace()
        waiting.behindRequest = waiting.quiet
        slow.behindRequest = slow.quiet
        print(Report.row(["", "question", "cut", "never", "half", "nine of ten", "most", "final text after that"]))
        for (name, pace) in [("before", slow), ("now", waiting), ("now, once it is whole", .standard)] {
            for isAsked in [false, true] {
                let ends = runs.compactMap { run in recordings.first { $0.sentence.id == run.sentence && $0.voice == run.voice }.map { (run, end(of: run, $0, pace, isAsked)) } }
                let waits = ends.compactMap { run, end in end.flatMap { end in run.said.last.map { end - $0.end } } }.sorted(), cut = ends.filter { run, end in end ?? .infinity < (run.said.last?.end ?? 0) }
                let at = { (share: Double) in Report.milliseconds(waits.isEmpty ? 0 : waits[min(Int(Double(waits.count) * share), waits.count - 1)]) }
                print(Report.row([name, isAsked ? "asked early" : "new", "\(cut.count) of \(ends.count)", "\(ends.count { $0.1 == nil })", at(0.5), at(0.9), at(1), Report.milliseconds(Report.median(runs.map(\.wait)))]))
                cut.forEach { print("  cut: \($0.0.written)") }
            }
        }
    }

    /// As in the app.
    private func isWhole(_ words: String) -> Bool { HandsFreeWords.count(in: words) >= 4 && !HandsFreeWords.goOn(words) && QuestionPurpose(of: words) != .unclear }

    /// Nil if it never counts as over. Behind the recording it stays quiet, and the last text is settled then.
    private func end(of run: LiveRun, _ recording: Recording, _ pace: SpokenTurn.Pace, _ isAsked: Bool) -> Double? {
        let start = ContinuousClock.now, at = { (seconds: Double) in start + .seconds(seconds) }
        let sound = recording.sound + [Float](repeating: 0.0003, count: Int(4 * Recording.sampleRate)), pieces = sound.microphonePieces.map { Mix.loudness(Array($0)) }
        var turn = SpokenTurn(pace: pace), voice = SpeechEnd(), heard = 0, read = 0
        for time in stride(from: Self.step, through: Double(pieces.count) * 0.1, by: Self.step) {
            while heard < pieces.count, Double(heard + 1) * 0.1 <= time {
                let until = at(Double(heard + 1) * 0.1)
                voice = voice.hearing(.init(level: min(max((20 * log10(Double(pieces[heard]) + 1e-9) + 50) / 38, 0), 1), until: until), at: until)
                turn = turn.voice(quietFor: voice.quiet(at: until), at: until)
                heard += 1
            }
            while read < run.texts.count, run.texts[read].at <= time {
                turn = turn.hearing(run.texts[read].text, at: at(time))
                if run.texts[read].isSettled == true { turn = turn.settling() }
                read += 1
            }
            let hint = SpokenTurn.Hint(isWhole: run.kind == "command" && read == run.texts.count, isAsked: isAsked, isRequest: isWhole(turn.text), tellsSettled: true)
            if !turn.text.isEmpty, turn.isOver(at: at(time), hint) { return time }
        }
        return nil
    }
}
