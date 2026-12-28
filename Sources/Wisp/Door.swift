import WispDoor
import WispHandsCore

/// One connection, and what counts for it.
@MainActor
final class DoorVisitor {
    let sender: DoorSender
    let host: DoorHost
    /// What it saw last, without the pictures.
    var look: ScreenLook?
    var task: DoorTask?

    init(_ sender: DoorSender, host: DoorHost) { (self.sender, self.host) = (sender, host) }
}
