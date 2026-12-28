/// The person has said yes, and then the step could not be done, because it needed their hands for longer than it may wait. Claude tries it again, and nobody
/// is asked twice about the same thing: as long as nothing of it has arrived anywhere, and nothing else was done since.
struct UnusedYes {
    let command: HandCommand
    let concern: Concern
    let context: ActionContext

    func holds(for command: HandCommand, _ concern: Concern, in now: ActionContext) -> Bool {
        guard command == self.command, concern == self.concern, now.isSamePlace(as: context), now.hasSameFocus(as: context), now.showsSame(as: context) else {
            return false
        }
        return concern != .risk(.send) || now.hasSameDraft(as: context) && context.hasSameDraft(as: now)
    }
}
