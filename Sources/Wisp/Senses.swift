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
    /// Checks of proofs. Reads no selection.
    var proofs = ProofDesk()
    /// What is held back of an answer with "Hints first" on.
    var tutor = Tutor()
    /// In memory only, so that no test ever reads or writes the user's boards.
    var shelf = BoardShelf()
    var clipboard = Clipboard.general
    var keyboard = Keyboard.mac

    /// What the app uses. The default speaker, which tests get, has no natural voice, so that no test can ever fetch it. The default
    /// shelf has no folder, so that nothing else would keep boards, and the default desk for proofs never sees what the user selected.
    static var live: Senses {
        Senses(
            speaker: Speaker(natural: NaturalVoice()), proofs: .live, shelf: BoardShelf(folder: BoardShelf.standardFolder)
        )
    }
}
