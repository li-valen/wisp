import Foundation
import WispCore
import WispEars

/// What hands-free makes of rooms in which nobody talks, and of soft voices: how many sentences go out, with and without the proof that somebody has said them.
/// The readings are kept in the folder, so other limits can be tried in a moment.
struct RoomTrial {
    private static let file = "room.jsonl"

    let folder: URL

    func run() async throws {
        // `WISP_EARS_EVERY=4` takes every fourth sound, for a first look.
        let every = ProcessInfo.processInfo.environment["WISP_EARS_EVERY"].flatMap(Int.init) ?? 1
        let samples = try (RoomSample.noises + RoomSample.voices(in: folder)).enumerated().filter { $0.offset % every == 0 }.map(\.element), readings = try await read(samples)
        let results = samples.compactMap { sample in readings[sample.key].map { (sample, RoomHearing(sample, $0)) } }
        for (kind, all) in Dictionary(grouping: results, by: \.0.kind).sorted(by: { $0.key < $1.key }) {
            let ends = all.map { (sample: $0.0, hearing: $0.1, before: $0.1.end(needsProof: false), after: $0.1.end(needsProof: true)) }
            print("\(kind): \(all.count) sounds, \(Int(all.map { Double($0.0.sound.count) / Recording.sampleRate }.reduce(0, +) / 60)) min, words written in \(all.count { $0.1.certainty != nil })")
            print("  without the proof \(ends.count { $0.before != .nothing }) began and \(ends.count { $0.before == .asked }) went out, with it \(ends.count { $0.after != .nothing }) and \(ends.count { $0.after == .asked })")
            for end in ends where end.sample.sentence == nil ? end.after != .nothing : end.after != end.before { print("  \(end.before) -> \(end.after) \(end.sample.name) \(end.sample.level): \(end.hearing.summary)") }
        }
        Self.limits(results.map { ($0.0.sentence != nil, $0.1) })
    }

    private static func limits(_ all: [(isVoice: Bool, hearing: RoomHearing)]) {
        for isVoice in [true, false] {
            let some = all.filter { $0.isVoice == isVoice }.map(\.hearing), sure = some.compactMap(\.certainty).sorted(), long = some.compactMap(\.perWord).sorted(), swing = some.compactMap(\.swing).sorted()
            let text = { (values: [Double]) in values.isEmpty ? "-" : [0, 0.02, 0.1, 0.5, 0.9, 1].map { String(format: "%.2f", values[min(Int(Double(values.count) * $0), values.count - 1)]) }.joined(separator: " ") }
            print("\(isVoice ? "Voices" : "Noises") (least, 2 %, 10 %, half, 90 %, most): certainty \(text(sure)) | voice per word \(text(long)) | swing \(text(swing))")
        }
    }

    private func read(_ samples: [RoomSample]) async throws -> [String: RoomReading] {
        let file = folder.appending(path: Self.file)
        let kept = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").compactMap { try? JSONDecoder().decode(RoomReading.self, from: Data($0.utf8)) } ?? []
        let known = Dictionary(kept.map { ($0.key, $0) }, uniquingKeysWith: { $1 }), missing = samples.filter { known[$0.key] == nil }
        guard !missing.isEmpty else { return known }
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let out = try FileHandle(forWritingTo: file)
        try out.seekToEnd()
        let parakeet = try await Places.reader()
        var all = known
        for sample in missing {
            let reading = try await sample.read(by: parakeet)
            all[reading.key] = reading
            try out.write(contentsOf: JSONEncoder().encode(reading) + Data("\n".utf8))
        }
        return all
    }
}

/// One sound on its way through the rules of the app, on a clock that is made up.
struct RoomHearing {
    enum End: Equatable {
        /// Left alone: no picture, no early question, no task that rests.
        case nothing
        /// It was taken for a question, and at the end it was none.
        case begun
        case asked
    }

    private static let step = 0.05, piece = 0.1
    /// The scale of the meter in the app.
    private static let quiet = -50.0, span = 38.0

    private let sample: RoomSample, reading: RoomReading
    private let levels: [(level: Double, decibels: Double)]
    private let start = ContinuousClock.now

    init(_ sample: RoomSample, _ reading: RoomReading) {
        var band = VoiceBand(sampleRate: Recording.sampleRate)
        (self.sample, self.reading) = (sample, reading)
        levels = sample.sound.microphonePieces.map { piece in
            let all = 20 * log10(max(Double(Mix.loudness(Array(piece))), 1e-9))
            return (min(max((all - Self.quiet) / Self.span, 0), 1), Array(piece).withUnsafeBufferPointer { band.decibels(of: [$0]) })
        }
    }

    private var last: RoomReading.Read? { reading.reads.last { !$0.text.isEmpty } }
    private var room: RoomLevel { levels.enumerated().reduce(RoomLevel()) { $0.hearing($1.element.decibels, until: at(Double($1.offset + 1) * Self.piece)) } }
    var certainty: Double? { last?.certainty }
    var perWord: Double? { last.map { room.voice(since: start).length / .seconds(1) / Double(max(HandsFreeWords.count(in: $0.text), 1)) } }
    var swing: Double? { last.map { _ in room.voice(since: start).swing } }

    var summary: String {
        let voice = room.voice(since: start)
        return String(format: "certainty %.2f, voice %.1f s, swing %.1f: ", certainty ?? 0, voice.length / .seconds(1), voice.swing) + "\"\(last?.text.prefix(70) ?? "")\""
    }

    private func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    /// One word is enough for a command, and those of the trial are.
    private func isMeant(_ text: String) -> Bool { HandsFreeWords.saySomething(text) || HandsFreeWords.endsIt(text) || sample.sentence?.isCommand == true && !text.isEmpty }

    private func isSaid(_ text: String, _ certainty: Double?, in room: RoomLevel) -> Bool {
        let isForeign = SpokenLanguage.isForeign(text, to: [Locale(identifier: "en-US")])
        return SpokenProof(voice: room.voice(since: start), certainty: certainty).isEnough(for: text, isKnownLanguage: !isForeign)
    }

    func end(needsProof: Bool) -> End {
        var turn = SpokenTurn(), room = RoomLevel(), voice = SpeechEnd(), hasBegun = false, heard = 0, read = 0
        for time in stride(from: Self.step, through: Double(levels.count) * Self.piece, by: Self.step) {
            while heard < levels.count, Double(heard + 1) * Self.piece <= time {
                let until = at(Double(heard + 1) * Self.piece)
                room = room.hearing(levels[heard].decibels, until: until)
                voice = voice.hearing(.init(level: levels[heard].level, decibels: levels[heard].decibels, until: until), at: until)
                turn = turn.voice(quietFor: voice.quiet(at: until), at: until)
                heard += 1
            }
            while read < reading.reads.count, reading.reads[read].at <= time {
                turn = turn.hearing(reading.reads[read].told, at: at(time))
                if reading.reads[read].settled { turn = turn.settling() }
                read += 1
            }
            guard read > 0, !turn.text.isEmpty else { continue }
            let latest = reading.reads[read - 1]
            hasBegun = hasBegun || isMeant(turn.text) && (!needsProof || isSaid(turn.text, latest.certainty, in: room))
            if hasBegun, turn.isOver(at: at(time), .init(tellsSettled: true)) { return isAsked(turn, latest, needsProof ? room : nil) ? .asked : .begun }
        }
        // Behind a sentence it stays quiet, so it would end a moment later.
        guard hasBegun, sample.sentence != nil, let latest = reading.reads.last else { return hasBegun ? .begun : .nothing }
        return isAsked(turn, latest, needsProof ? room : nil) ? .asked : .begun
    }

    private func isAsked(_ turn: SpokenTurn, _ latest: RoomReading.Read, _ room: RoomLevel?) -> Bool {
        isMeant(latest.text) && HandsFreeWords.agree(turn.text, latest.text) && (room.map { isSaid(latest.text, latest.certainty, in: $0) } ?? true)
    }
}
