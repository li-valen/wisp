import Foundation
import WispCore
import WispEars

/// Runs Apple's recognizer and Parakeet over the same recordings. Plays nothing, listens to no microphone, and fetches nothing.
@main
struct EarsBench {
    static let usage = """
    EarsBench make <folder>            makes the recordings
    EarsBench errors <folder> [conditions] [names] [8]   words that were wrong, and names and commands
    EarsBench live <folder> [conditions] [0.2]   texts while the sound goes on, at the speed of a voice
    EarsBench ahead <folder>           when the question would have gone out in that live trial
    EarsBench turns <folder>           the same without a key: how long after the last word, and whether a sentence is cut
    EarsBench texts <folder>           the texts of ever longer beginnings, to try rules on
    EarsBench start <folder> [gpu]     how long the model takes to load, and its memory
    EarsBench nothing                  what is written when nobody speaks
    EarsBench room <folder>            what goes out without a key: of rooms where nobody talks, and of soft voices
    EarsBench work <folder> [stops, others]   "stop" and other talk while Wisp works, with noise, talk, music and a game around it
    EarsBench commands <folder>        commands that are done while somebody still talks
    EarsBench over <folder> [reads]    talking over Wisp's own voice, in made-up rooms
    """

    static func main() async throws {
        let words = Array(CommandLine.arguments.dropFirst())
        setvbuf(stdout, nil, _IOLBF, 0)  // so that a long trial shows where it is
        guard let task = words.first else { return print(usage) }
        let folder = words.count > 1 ? URL(filePath: words[1], directoryHint: .isDirectory) : nil
        let conditions = words.dropFirst(2).compactMap(Condition.init(rawValue:))
        switch (task, folder) {
        case ("make", let folder?): try await RecordingMaker(folder: folder, voiceFolder: Places.voice).make(Sentences.all)
        case ("errors", let folder?): try await ErrorTrial(
            folder: folder, conditions: conditions.isEmpty ? [.clean] : conditions, hasNames: words.contains("names"), together: words.compactMap(Int.init).first ?? 1
        ).run()
        case ("live", let folder?):
            try await LiveTrial(folder: folder, conditions: conditions.isEmpty ? [.clean] : conditions, pace: .init(every: .seconds(words.compactMap(Double.init).first ?? 0.2), share: 0.5)).run()
        case ("texts", let folder?): try await PrefixTrial(folder: folder).run()
        case ("ahead", let folder?): try AheadTrial(usesSettled: !words.contains("unsettled"), folder: folder).run()
        case ("room", let folder?): try await RoomTrial(folder: folder).run()
        case ("turns", let folder?): try TurnTrial(folder: folder).run()
        case ("work", let folder?): try await WorkTrial(folder: folder).run(only: words.dropFirst(2).first)
        case ("commands", let folder?): try await CommandTrial(folder: folder).run()
        case ("over", let folder?): try await OverTrial(folder: folder).run(reads: words.contains("reads"))
        case ("nothing", _): try await NothingTrial().run()
        case ("start", let folder?): try await StartTrial(folder: folder).run(units: words.contains("gpu") ? .cpuAndGPU : .cpuAndNeuralEngine)
        default: print(usage)
        }
    }
}

/// Where the finished Wisp keeps its files.
enum Places {
    static var wisp: URL { URL.applicationSupportDirectory.appending(path: "Wisp", directoryHint: .isDirectory) }
    static var voice: URL { wisp.appending(path: "voice", directoryHint: .isDirectory) }
    /// The one that only knows English, if `WISP_EARS_ENGLISH` says where it is.
    static var english: URL? { ProcessInfo.processInfo.environment["WISP_EARS_ENGLISH"].map { URL(filePath: $0, directoryHint: .isDirectory) } }
    /// What Wisp hears with: both models, if the second one is here.
    static func reader() async throws -> any SpeechReading {
        let first = try await Parakeet(folder: parakeet).rehearsed()
        guard let english else { return first }
        return SecondReader(first, and: try await Parakeet(folder: english, kind: .english).rehearsed())
    }
    static var parakeet: URL { wisp.appending(path: "ears/parakeet-ultra-coreml", directoryHint: .isDirectory) }
}
