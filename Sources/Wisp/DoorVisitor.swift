import Foundation
import WispCore
import WispDoor
import WispHandsCore

/// One connection, and what counts for it. It has a talk with Wisp of its own, and hears nothing of the person's.
@MainActor
final class DoorVisitor {
    let id = UUID()
    let sender: DoorSender
    let host: DoorHost
    /// What it saw last, without the pictures.
    var look: ScreenLook?
    var task: DoorTask?

    var conversation = Conversation()
    /// What became of its tasks.
    let log = TaskLog()

    init(_ sender: DoorSender, host: DoorHost) { (self.sender, self.host) = (sender, host) }

    func forget() {
        conversation = Conversation()
        log.forget()
    }

    /// Whoever unlocks the Mac may be somebody else, and what was seen before is not for them.
    func forgetWhatWasSeen() {
        look = nil
        task?.dropLook()
    }
}

/// An answer goes by these and leaves something behind in them. They belong to whoever has asked: a guest of the door, or else the person, whose own
/// ones stay as they are meanwhile. What always means the person, as the panel does, uses the own ones.
extension AppState {
    var conversation: Conversation {
        get { door.guest?.conversation ?? ownConversation }
        set { if let guest = door.guest { guest.conversation = newValue } else { ownConversation = newValue } }
    }
}
