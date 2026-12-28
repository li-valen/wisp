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
    let proofs = ProofDesk()
    /// What it costs and how long it takes does not stand under the person's last answer.
    let record = AnswerRecord()
    /// Nobody there learns or looks at the screen, so these hold nothing back and offer nothing.
    let tutor = Tutor(window: { nil }), handover = Handover()

    init(_ sender: DoorSender, host: DoorHost) { (self.sender, self.host) = (sender, host) }

    func forget() {
        conversation = Conversation()
        log.forget()
        proofs.close()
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
    var tutor: Tutor { door.guest?.tutor ?? ownTutor }
    var proofs: ProofDesk { door.guest?.proofs ?? ownProofs }
    var record: AnswerRecord { door.guest?.record ?? ownRecord }

    var conversation: Conversation {
        get { door.guest?.conversation ?? ownConversation }
        set { if let guest = door.guest { guest.conversation = newValue } else { ownConversation = newValue } }
    }
}
