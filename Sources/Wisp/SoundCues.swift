import AVFoundation

/// The short sounds that say "listening", "got it" and "a question for you" without a look at the screen.
@MainActor
protocol CuePlaying {
    func play(_ cue: Cue)
}

enum Cue: String, CaseIterable {
    case listen, heard
    /// Wisp waits for a yes before a risky step.
    case ask
    /// The camera click of macOS, for a screenshot. Its file belongs to the system and not to Wisp.
    case shutter

    static let ownFiles = allCases.filter { $0 != .shutter }
}

/// Keeps the cues loaded, so that one is heard the moment the keys go down.
@MainActor
final class SoundCues: CuePlaying {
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
        guard cue == .shutter else { return bundle.url(forResource: cue.rawValue, withExtension: "wav") }
        return URL(filePath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif")
    }

    func play(_ cue: Cue) {
        guard Switch.sounds.isOn(in: defaults), let player = players[cue] else { return }
        player.currentTime = 0
        player.play()
    }
}
