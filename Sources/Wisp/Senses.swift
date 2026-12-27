/// What Wisp hears, sees, speaks, draws and copies with, where boards are kept, which keys it listens to, and what it is allowed to do.
/// Tests and the speed bench put stand-ins here.
@MainActor
struct Senses {
    var permissions = Permissions()
    var dictation = Dictation()
    var speaker = Speaker()
    var camera = Camera.screens
    var cues: any CuePlaying = SoundCues()
    var drawings = Drawings()
    /// In memory only, so that no test ever reads or writes the user's boards.
    var shelf = BoardShelf()
    var clipboard = Clipboard.general
    var keyboard = Keyboard.mac

    /// What the app uses. The default speaker, which tests get, has no natural voice, so that no test can ever fetch it, and the
    /// default shelf has no folder, so that nothing else would keep boards.
    static var live: Senses { Senses(speaker: Speaker(natural: NaturalVoice()), shelf: BoardShelf(folder: BoardShelf.standardFolder)) }
}
