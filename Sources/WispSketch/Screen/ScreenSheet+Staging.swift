import CoreGraphics
import WispCanvas

public extension ScreenSheet {
    /// Where the companion rests while this note is talked about: next to its label, or next to the note itself, and on nothing of it. Nil when
    /// there is no note.
    var staging: MarkStaging? {
        guard let plan = plans.first else { return nil }
        let (label, size) = (plan.tags.first?.frame, MarkStaging.companion)
        let ground = ground.taking(plan.zones), places = ScreenGround.around(label ?? plan.target, size, gap: 3)
        let place = ground.best(places, sparing: plan.target) ?? ground.inside(places[0])
        return MarkStaging(standing: CGPoint(x: place.midX, y: place.midY), beside: plan.target, label: label)
    }
}
