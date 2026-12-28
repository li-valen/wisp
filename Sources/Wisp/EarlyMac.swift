import HeadStartCore
import HeadStartMac
import WispCore
import WispHandsCore

/// What a head start has to know of the Mac, and the one thing that it may do there: bring an app forward. No picture, no title and no
/// permission is needed for it. Tests put a made-up Mac here. Without one nothing is done early.
@MainActor
struct EarlyMac {
    /// What is in front, where the pointer is, and how often something was clicked or scrolled.
    var mark: () -> ScreenMark
    /// How often a key was pressed that is not held to talk. Another one means another app's shortcut.
    var keyPresses: (TalkShortcut) -> UInt32 = { _ in 0 }
    /// Everything that can be opened by name.
    var apps: () -> [AppName] = { [] }
    /// The person's own folders, for "open my Projects folder".
    var folders: () -> [OpenNames.Folder] = { [] }
    var bringForward: (AppName) async throws -> Void = { _ in throw MacAppError.notFound }
    /// Reads the application folders, which takes a moment. `apps` then knows what is new.
    var findApps: () async -> Void = {}

    static func real() -> EarlyMac {
        let (apps, keyboard) = (MacApps(), Keyboard.mac)
        return EarlyMac(
            mark: MacScreen.mark, keyPresses: { presses(beside: $0, on: keyboard) }, apps: { apps.names }, folders: HomeFolders.all, bringForward: apps.bringForward,
            findApps: { await apps.refresh() }
        )
    }

    /// Counted as `Hotkey` does it, which only looks a few times a second. An ordinary key counts itself, and no other app gets it.
    static func presses(beside shortcut: TalkShortcut, on keyboard: Keyboard) -> UInt32 {
        guard shortcut.stroke == nil else { return 0 }
        return keyboard.keyPressesByHand() &+ (shortcut.changesClicks ? keyboard.mouseUse() : 0)
    }
}
