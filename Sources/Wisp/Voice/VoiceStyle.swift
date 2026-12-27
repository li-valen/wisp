import AVFoundation

/// Kokoro's own recorded voices. Wisp offers these four and has no way to add or copy a voice.
enum VoiceName: String, CaseIterable, Sendable {
    case heart = "af_heart"
    case bella = "af_bella"
    case michael = "am_michael"
    case fenrir = "am_fenrir"

    var displayName: String {
        switch self {
        case .heart: return "Heart"
        case .bella: return "Bella"
        case .michael: return "Michael"
        case .fenrir: return "Fenrir"
        }
    }
}

/// Who speaks, and how fast.
struct VoiceStyle: Equatable, Sendable {
    static let speeds = 0.8...1.5
    static let standardSpeed = 1.15
    static let speedStep = 0.05

    /// Nil stands for the voice that comes with macOS.
    let name: VoiceName?
    /// 1 is the voice's own pace.
    let speed: Double

    init(name: VoiceName? = .heart, speed: Double = standardSpeed) {
        self.name = name
        self.speed = speed.isFinite ? min(max(speed, Self.speeds.lowerBound), Self.speeds.upperBound) : Self.standardSpeed
    }
}

extension VoiceStyle {
    /// The same pace for the voice of macOS, whose scale is steeper above the normal pace than below it (measured).
    var macRate: Float {
        AVSpeechUtteranceDefaultSpeechRate + Float((speed - 1) * (speed > 1 ? 0.17 : 0.5))
    }

    private static let nameKey = "voice"
    private static let speedKey = "voiceSpeed"
    private static let macVoice = "macos"

    init(from defaults: UserDefaults) {
        let saved = defaults.string(forKey: Self.nameKey)
        let speed = defaults.object(forKey: Self.speedKey) as? Double ?? Self.standardSpeed
        self.init(name: saved == Self.macVoice ? nil : saved.flatMap(VoiceName.init) ?? .heart, speed: speed)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(name?.rawValue ?? Self.macVoice, forKey: Self.nameKey)
        defaults.set(speed, forKey: Self.speedKey)
    }
}
