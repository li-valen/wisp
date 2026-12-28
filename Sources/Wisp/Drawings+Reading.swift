import Foundation
import WispCanvas
import WispCore

/// What is looked up in the pictures of an answer: where something is, and what color it has. Marks go by that, so the first one waits a moment
/// for it.
extension Drawings {
    /// What is still being looked at, by the numbers of the screens.
    struct Reading {
        /// The pictures it is about. A step takes new ones.
        let look = UUID()
        let start: Date
        var unseen: Set<Int> = []

        /// How long a mark waits, in seconds since the answer began.
        static let patience = 0.1
    }

    /// Looks at them off the main thread. Marks that are drawn already keep the shape they have.
    func readPictures() {
        answer.reading = Reading(start: now())
        guard answer.isDrawing else { return }
        for screen in screens where screen.texture == nil && answer.pictures.indices.contains(screen.id - 1) {
            let image = answer.pictures[screen.id - 1].image
            if !image.jpeg.isEmpty { read(image, of: screen) }
        }
    }

    private func read(_ image: ScreenImage, of screen: DrawnScreen) {
        let (id, size, look) = (screen.id, screen.displayFrame.size, answer.reading.look)
        answer.reading.unseen.insert(id)
        Task { [weak self] in
            let texture = await Task.detached(priority: .userInitiated) { ScreenTexture(data: image.jpeg, size: size) }.value
            self?.takes(texture, of: id, look)
        }
    }

    private func isWanted(_ look: UUID) -> Bool { answer.reading.look == look && (answer.isRunning || !answer.queue.isEmpty) }

    private func takes(_ texture: ScreenTexture?, of id: Int, _ look: UUID) {
        guard isWanted(look) else { return }
        answer.reading.unseen.remove(id)
        screens = screens.map { $0.id == id && !$0.isBegun ? $0.with(texture: texture) : $0 }
    }

    /// What was made of a picture takes some 15 MB for a large display. Once everything is drawn, only marks that can be seen still need it.
    func letGoOfPictures() {
        guard !answer.isRunning, answer.queue.isEmpty else { return }
        guard screens.contains(where: { $0.marks.isEmpty && $0.texture != nil }) else { return }
        screens = screens.map { $0.marks.isEmpty ? $0.with(texture: nil) : $0 }
    }

    /// Whether it has to wait for its picture. The voice does not wait.
    func isTooEarly(for job: PenQueue.Job) -> Bool {
        guard case let .mark(layer, _) = job.kind, let screen = screens.first(where: { $0.layer == layer }) else { return false }
        return answer.reading.unseen.contains(screen.id) && now().timeIntervalSince(answer.reading.start) < Reading.patience
    }
}
