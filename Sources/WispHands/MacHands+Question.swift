import CoreGraphics
import WispHandsCore

extension MacHands {
    /// A process that shows a question of macOS may say nothing about its window. Then nothing seems to cover the thing below it, and the mouse would
    /// answer the question. Asks no app: the window server knows whose window is on top.
    func checkQuestion(at points: CGPoint?...) throws {
        guard let owners = probe.desktop.windowOwners() else { return }
        let asks = { (point: CGPoint) in PermissionQuestion.isShown(by: owners.owner(point).flatMap(probe.desktop.bundleID)) }
        if points.compactMap({ $0 }).contains(where: asks) { throw HandsFailure.permissionQuestion }
    }
}
