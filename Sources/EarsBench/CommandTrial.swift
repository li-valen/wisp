import Foundation
import HeadStartCore
import WispCore
import WispEars
import WispHandsCore

/// Commands that are done while somebody still talks: how long after their last word, by the rules of the app and with those before, and whether anything was done
/// that the whole sentence did not mean.
struct CommandTrial {
    private static let rate = Recording.sampleRate, step = 0.2
    /// What is said, and what has to be done by the time that it is over. What is left goes to Claude.
    private static let made: [(words: String, does: [String])] = [
        ("Open Notes and scroll down and make it louder.", ["open notes", "scroll down", "make it louder"]), ("Scroll down and then open Safari.", ["scroll down", "open safari"]),
        ("Turn the volume down and open Mail.", ["turn the volume down", "open mail"]), ("Open Calendar and tell me what is on it today.", ["open calendar"]),
        ("Scroll up and zoom in.", ["scroll up", "zoom in"]), ("Volume forty.", ["volume forty"]), ("Open Notes.", ["open notes"]), ("Scroll down.", ["scroll down"]), ("Make it louder.", ["make it louder"]),
        ("Open Notes and write a list of the planets.", ["open notes"]), ("Mute the sound and scroll down a bit.", ["mute the sound", "scroll down a bit"]),
        // These mean something else as a whole.
        ("Open Notes on my phone.", []), ("Open Notes, no wait, open Mail.", []), ("Scroll down to the part about taxes.", []), ("Make it louder than the music in the video.", []),
        ("How do I open Notes and scroll down?", []), ("Delete the last word and scroll down.", []), ("Click and open Notes.", []), ("Send it and open Mail.", []), ("Why does it scroll down and open Notes?", []),
        ("Do not open Notes and scroll down.", []), ("Open Notes and Calendar next to each other.", []),
    ]
    private static let names = OpenNames(
        apps: { ["Notes", "Calendar", "Safari", "Mail", "Notion", "Figma", "Xcode", "Obsidian", "Visual Studio Code", "Messages", "Music"].map { AppName(name: $0, isRunning: true) } }, folders: { [] }
    )

    let folder: URL

    private struct Done { let words: String, at: Double, isLive: Bool }

    func run() async throws {
        let reader = try await Places.reader(), place = folder.appending(path: "commands", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        var (now, before, wrong, missed) = ([Double](), [Double](), [String](), [String]())
        for (index, sentence) in Self.made.enumerated() {
            for voice in RecordingMaker.macVoices.prefix(4) {
                let file = place.appending(path: "\(index)-\(voice.lowercased()).wav")
                if !FileManager.default.fileExists(atPath: file.path) { try RecordingMaker.say(sentence.words, voice: voice, to: file) }
                let sound = try Recording.samples(of: file), whole = try await reader.speech(of: sound, in: "en", expecting: [], hasHeard: false)
                let said = LiveTrial.words(of: whole), (live, end) = try await Self.play(sound, reader)
                for done in live where done.isLive && !sentence.does.contains(Self.plain(done.words)) { wrong.append("\(voice): \"\(sentence.words)\" -> did \"\(done.words)\"") }
                var from = 0
                for command in sentence.does {
                    let last = Self.lastWord(of: command, in: said, from: &from)
                    if let one = live.first(where: { Self.plain($0.words) == command }), let last { now.append(one.at - last) } else { missed.append("\(voice): \"\(command)\" of \"\(whole.text)\"") }
                    if let last { before.append(end.before - last) }
                }
            }
        }
        Self.tell("with the rules before, after the whole sentence", before)
        Self.tell("now", now)
        print("done although the whole sentence means something else: \(wrong.count) of \(Self.made.count * 4) sentences")
        wrong.forEach { print("  " + $0) }
        print("not done by itself: \(missed.count)")
        missed.forEach { print("  " + $0) }
        try await recorded(reader)
    }

    /// The sentences of the bench. Most of them are questions, and nothing may be done for those.
    private func recorded(_ reader: any SpeechReading) async throws {
        var count = 0
        for recording in try Recording.all(in: folder, sentences: Sentences.all) {
            let (live, _) = try await Self.play(recording.sound, reader)
            count += 1
            for done in live where done.isLive { print("  \(recording.sentence.isCommand ? "command" : "SENTENCE"): \"\(recording.sentence.written)\" -> did \"\(done.words)\"") }
        }
        print("\(count) recordings of the bench, see above for what was done live")
    }

    private static func tell(_ name: String, _ times: [Double]) {
        let sorted = times.sorted()
        guard !sorted.isEmpty else { return }
        print(String(format: "%@: %d commands, %.0f ms after their last word in the median, %.0f at worst", name, sorted.count, sorted[sorted.count / 2] * 1000, (sorted.last ?? 0) * 1000))
    }

    private static func wish(_ words: String) -> InstantWish? { InstantWords.wish(in: words, isSpoken: true, among: names) }
    private static func plain(_ words: String) -> String {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ").replacingOccurrences(of: "40", with: "forty")
    }

    private static func lastWord(of command: String, in said: [LiveRun.Word], from: inout Int) -> Double? {
        let words = command.split(separator: " ").map(String.init)
        for start in from ..< max(from, said.count - words.count + 1) where zip(words, said[start...]).allSatisfy({ plain($1.word) == $0 }) {
            from = start + words.count
            return said[from - 1].end
        }
        return nil
    }

    /// By the rules of the app, on a clock that is made up. A reading is there a moment after its sound.
    private static func play(_ sound: [Float], _ reader: any SpeechReading) async throws -> (done: [Done], end: (before: Double, now: Double)) {
        let start = ContinuousClock.now, at = { (seconds: Double) in start + .seconds(seconds) }, late = 0.08
        let room = RoomSounds.make("fan", seconds: Double(sound.count) / rate + 4, decibels: -62, seed: 3), all = room.indices.map { room[$0] + (sound.indices.contains($0) ? sound[$0] : 0) }
        let pieces = all.microphonePieces.map { Mix.loudness(Array($0)) }
        var slow = SpokenTurn.Pace()
        (slow.quiet, slow.onceAsked, slow.behindCommand, slow.behindRequest) = (.milliseconds(1200), .milliseconds(900), .milliseconds(600), .milliseconds(1200))
        var turns = (before: SpokenTurn(pace: slow), now: SpokenTurn()), ends: (before: Double?, now: Double?) = (nil, nil)
        var voice = SpeechEnd(), text = LiveText(), live = LiveCommands(), done: [Done] = [], heard = 0, hasHeard = false
        for index in 1 ... Int(Double(all.count) / rate / step) {
            let now = Double(index) * step
            while heard < pieces.count, Double(heard + 1) * 0.1 <= now + 0.001 {
                let until = at(Double(heard + 1) * 0.1)
                voice = voice.hearing(.init(level: min(max((20 * log10(Double(pieces[heard]) + 1e-9) + 50) / 38, 0), 1), until: until), at: until)
                turns = (turns.before.voice(quietFor: voice.quiet(at: until), at: until), turns.now.voice(quietFor: voice.quiet(at: until), at: until))
                heard += 1
            }
            let speech = try await reader.speech(of: Array(all[..<min(Int(now * rate), all.count)]), in: "en", expecting: [], hasHeard: hasHeard)
            hasHeard = hasHeard || !speech.text.isEmpty
            text = text.reading(speech.text, after: now)
            turns = (turns.before.hearing(text.told, at: at(now + late)), turns.now.hearing(text.told, at: at(now + late)))
            if text.isSettled { turns = (turns.before.settling(), turns.now.settling()) }
            while ends.now == nil, let next = live.next(in: text.told, isAtRest: text.isSettled && !turns.now.isVoiceHeard, wish: wish) {
                live = next.after
                done.append(Done(words: next.words, at: now + late, isLive: true))
            }
            for tick in 0 ..< 4 {
                let time = now + late + Double(tick) * 0.05
                if ends.before == nil, turns.before.isOver(at: at(time), .init(isWhole: InstantWords.isComplete(text.told), tellsSettled: true)) { ends.before = time + 0.1 }
                if ends.now == nil, turns.now.isOver(at: at(time), .init(isWhole: InstantWords.isComplete(live.rest(of: text.told)), tellsSettled: true)) { ends.now = time + 0.1 }
            }
            if ends.before != nil, let end = ends.now {
                let rest = live.rest(of: text.told)
                if wish(rest) != nil { done.append(Done(words: rest, at: end, isLive: false)) }
                break
            }
        }
        return (done, (ends.before ?? 0, ends.now ?? 0))
    }
}
