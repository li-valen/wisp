import CoreGraphics
import WispCanvas
import WispCore

/// The companion sets out as soon as a place is known. Which words a mark is for is only certain once its whole sentence is written, and until then nothing is
/// drawn. So the way there costs nothing, and only its end changes if the aim does.
extension Drawings {
    /// The first thing that waits is due, but not certain. Called again and again until it is.
    func setsOut(for job: PenQueue.Job, _ haste: PenQueue.Haste) {
        guard answer.ahead != job.kind, !marksPlaces else { return }
        switch job.kind {
        case let .mark(layer, index):
            // Without its picture nobody knows which shape it gets, and an enlarged part is not worked out yet.
            guard let screen = screens.first(where: { $0.layer == layer }), !answer.reading.unseen.contains(screen.id), screen.notes[index] == nil,
                  !keeper.hidden.contains(layer), let staging = screen.staging(of: index) else { return }
            onSetOut?(.drawing(screen.job(for: staging, haste)))
        case let .point(target):
            guard !isLost(target) else { return }
            onSetOut?(.pointing(target))
        case .wipe: return
        }
        answer.ahead = job.kind
    }

    /// Call it once the voice has the words of a piece, and not before, or it would begin later: the sentence that a mark waits for may be whole now.
    func wordsCame() { if !answer.queue.isEmpty { goOn() } }

    /// It is not drawn after all.
    func skips(_ job: PenQueue.Job) {
        answer.queue.skips(job)
        comesBack()
    }

    /// Call it when something that waited may be gone. If the companion has set out for that, it comes back, unless it is wanted elsewhere now.
    func comesBack() {
        guard let ahead = answer.ahead, !answer.queue.waiting.contains(where: { $0.kind == ahead }) else { return }
        answer.ahead = nil
        if !isPenBusy { onCovered?() }
    }

    /// Where the companion flies ahead to.
    enum Way: Equatable {
        case drawing(PenJob)
        case pointing(PointTarget)
    }
}

extension DrawnScreen {
    /// How the companion draws this one.
    func job(for staging: MarkStaging, _ haste: PenQueue.Haste) -> PenJob {
        // A pen that only stands there has the companion where it rests.
        let way = staging.pen.mapped { fromCorner($0) }.within(haste.stroke), pen = staging.isStill ? way.mapped(PenHold.nib) : way
        return PenJob(pen: pen, rest: fromCorner(staging.rest), lean: staging.lean, limit: haste.flight, label: staging.label.map { fromCorner($0) })
    }
}
