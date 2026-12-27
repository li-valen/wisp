/// What Wisp hears, sees, speaks and draws with, and what it is allowed to do. Tests and the speed bench put stand-ins here.
@MainActor
struct Senses {
    var permissions = Permissions()
    var dictation = Dictation()
    var speaker = Speaker()
    var camera = Camera.screens
    var cues: any CuePlaying = SoundCues()
    var drawings = Drawings()
    var clipboard = Clipboard.general

    /// What the app uses. The default speaker, which tests get, has no natural voice, so that no test can ever fetch it.
    static var live: Senses { Senses(speaker: Speaker(natural: NaturalVoice())) }
}
