/// What Wisp hears, sees, speaks and draws with, where boards are kept, and what it is allowed to do. Tests and the speed bench put stand-ins here.
@MainActor
struct Senses {
    var permissions = Permissions()
    var dictation = Dictation()
    var speaker = Speaker()
    var camera = Camera.screens
    var cues: any CuePlaying = SoundCues()
    var drawings = Drawings()
    /// In memory only. The app itself passes one with a folder, so that no test ever reads or writes the user's boards.
    var shelf = BoardShelf()
}
