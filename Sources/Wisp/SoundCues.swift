import AVFoundation

/// The short sounds that say "listening" and "got it" without a look at the screen.
@MainActor
protocol CuePlaying {
    func play(_ cue: Cue)
}

enum Cue: String, CaseIterable {
    case listen, heard
}

/// Keeps the cues loaded, so that one is heard the moment the keys go down.
@MainActor
final class SoundCues: CuePlaying {
    static let defaultsKey = "sounds"

    private let players: [Cue: AVAudioPlayer]
    private let defaults: UserDefaults

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        players = Dictionary(uniqueKeysWithValues: Cue.allCases.compactMap { cue in
            // A cue is a nicety: without its file Wisp stays quiet, and the self-test reports the missing file.
            guard let url = Self.url(of: cue, in: bundle), let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
            player.prepareToPlay()
            return (cue, player)
        })
    }

    static func url(of cue: Cue, in bundle: Bundle) -> URL? {
        bundle.url(forResource: cue.rawValue, withExtension: "wav")
    }

    func play(_ cue: Cue) {
        guard defaults.object(forKey: Self.defaultsKey) as? Bool ?? true, let player = players[cue] else { return }
        player.currentTime = 0
        player.play()
    }
}
