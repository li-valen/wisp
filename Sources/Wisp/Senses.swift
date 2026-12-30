import Foundation
import LiveWatch
import ReflexCore
import ReflexMac
import WispDoor
import WispHands
import WispHandsCore

/// What Wisp hears, sees, speaks, draws, copies and acts with, where boards are kept, which keys it listens to, and what it is allowed to do.
/// Tests and the speed bench put stand-ins here.
@MainActor
struct Senses {
    var permissions = Permissions()
    /// "Open at login", made up here, so that no test ever adds anything to the Mac that it runs on.
    var loginItem = LoginItem()
    var dictation = Dictation()
    /// The microphones and languages to choose from. None, so that no test depends on the Mac that it runs on.
    var earParts = EarParts.nothing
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
    /// Off, and in memory only.
    var diary = Diary()
    /// What the person told Wisp to remember. In memory only and without apps, so that no test reads or writes theirs.
    var memory = Memory()
    /// Solvers for games and puzzles. Keeps nothing and knows none.
    var solvers = Solvers()
    /// Whether there is a newer Wisp. Never asks, so that no test uses the network.
    var updates = Updates()
    var clipboard = Clipboard.general
    /// How Claude Code comes in. Leads nowhere, so that no test ever opens the user's own.
    var door = Door()
    /// Whether the sound is on. Always, so that no test depends on the Mac that it runs on.
    var hearing = Hearing { false }
    var keyboard = Keyboard.mac
    /// What has to be known of the Mac to start before the person has finished talking. Nil, so nothing is done early.
    var early: EarlyMac?
    /// The mouse, the keyboard and the controls of other apps. Refuses, so that no test ever uses the real ones.
    var hands: @MainActor () throws -> HandsTools = { .refusing(HandsFailure.system("there are no hands")) }
    /// What reads web pages. Knows of none, so that no test ever reads the user's browser.
    var pages: any PageReading = NoPages()
    /// Whether "go back" and "reload" mean something in this app, or in the one in front. No, so that no test depends on what the person has open.
    var isBrowser: (pid_t?) -> Bool = { _ in false }
    /// The window of an app that lies on top. Finds none, for the same reason.
    var frontWindow: FrontWindowLook = { _ in nil }
    typealias FrontWindowLook = (pid_t) -> FrontWindow.Seen?
    /// Clicks in other apps, while a guide waits for one.
    var clicks = ClickHearing.none
    /// The volume. There is none, so that no test ever changes the sound of the Mac that it runs on.
    var knob = SoundKnob.none
    /// The question before a risky step. Says no, so that no test ever opens the window for it.
    var confirmRisk: ConfirmRisk = { _, _ in false }
    /// Gets the question and what shows the window that it is about.
    typealias ConfirmRisk = @MainActor (RiskQuestion, @escaping @MainActor () async -> Void) async -> Bool

    /// What the app uses. The default speaker, which tests get, has no natural voice, and the default ears no model of their own, so that no test can ever fetch them. The default
    /// shelf has no folder, so that nothing else would keep boards, and the default desk for proofs never sees what the user selected.
    /// Only here are there hands that really click and type, and only here an app is really opened early.
    static var live: Senses { liveWithoutEarParts.with(.mac) }

    /// Several features add to this call. The line above is out of their way, because nobody would notice at once if it got lost.
    private static var liveWithoutEarParts: Senses {
        let drawings = Drawings(reader: { ScreenReader.words(on: $0) })  // only here the words on the pictures are read
        let shelf = SolverShelf(file: SolverShelf.standardFile), question = EnginePanel(over: drawings), shop = EngineShop { await question.ask($0) }
        return Senses(
            loginItem: LoginItem(.mac), dictation: Dictation(ears: SystemEars(model: .standard())),
            speaker: Speaker(natural: NaturalVoice()), drawings: drawings, proofs: .live, shelf: BoardShelf(folder: BoardShelf.standardFolder),
            diary: Diary(folder: Diary.standardFolder), memory: .live, solvers: Solvers(shelf: shelf, engines: { shop.installed }), updates: .live, door: Door(at: .standard),
            hearing: Hearing { SoundOutput.isSilent() },
            early: .real(), hands: {
                try .mac(
                    isAllowed: { AccessibilityAccess.isGranted }, waking: WindowStream(isWanted: { Switch.watchTasks.isOn(in: .standard) })
                ).with(reflexes: drawings.reflexes(shelf: shelf, engines: shop))
            }, pages: PageReader(MacPages(), told: .saved(in: .standard)), isBrowser: FrontApp.isBrowser, frontWindow: FrontWindow.seen, clicks: .mac, knob: .mac, confirmRisk: RiskPanel(over: drawings).ask
        )
    }
}
