import Foundation
import WispCanvas
import WispCore

/// What is looked up in the pictures of an answer: where something is, what color it has, and which words are there. Marks go by that, so the
/// first one waits a moment for it.
extension Drawings {
    typealias Reader = @Sendable (ScreenImage) -> ReadPage?

    /// What was found, and what is still being read, by the numbers of the screens.
    struct Reading {
        /// The pictures it is about. A step takes new ones.
        let look = UUID()
        let start: Date
        var pages: [Int: ReadPage] = [:]
        var unseen: Set<Int> = [], unread: Set<Int> = []

        /// How long a mark waits, in seconds since the answer began. Reading the words takes a few tenths, and Claude mostly needs longer than that.
        static let patience = (picture: 0.1, words: 0.45)
    }

    /// Reads them off the main thread. Marks that are drawn already keep the shape they have.
    /// - Parameter isAnew: What is known of these screens is from an earlier picture of the same page.
    func readPictures(isAnew: Bool = false) {
        answer.reading = Reading(start: now())
        guard answer.isDrawing || marksPlaces else { return }
        for screen in screens where (isAnew || screen.texture == nil) && answer.pictures.indices.contains(screen.id - 1) {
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
        guard let reader, !answer.isAgain else { return }  // whoever looks for its things reads it
        answer.reading.unread.insert(id)
        Task { [weak self] in
            let page = await Task.detached(priority: .userInitiated) { reader(image) }.value
            self?.takes(page, of: id, look)
        }
    }

    private func isWanted(_ look: UUID) -> Bool { answer.reading.look == look && (answer.isRunning || !answer.queue.isEmpty) }

    private func takes(_ texture: ScreenTexture?, of id: Int, _ look: UUID) {
        guard isWanted(look) else { return }
        answer.reading.unseen.remove(id)
        if let texture { erases({ $0.id == id ? $0.moved(in: texture) : [] }, andPlaces: { _ in false }) }
        screens = screens.map { $0.id == id && !$0.isBegun ? $0.with(texture: texture) : $0 }
    }

    private func takes(_ page: ReadPage?, of id: Int, _ look: UUID) {
        guard isWanted(look) else { return }
        answer.reading.unread.remove(id)
        answer.reading.pages[id] = page
    }

    /// What was made of a picture takes some 15 MB for a large display, and its words are nobody's business. Once everything is drawn, only
    /// marks that can be seen still need it.
    func letGoOfPictures() {
        guard !answer.isRunning, answer.queue.isEmpty, answer.coming.isEmpty else { return }  // a board looks for a place with little to read
        if !answer.reading.pages.isEmpty { answer.reading.pages = [:] }
        guard screens.contains(where: { $0.marks.isEmpty && $0.texture != nil }) else { return }
        screens = screens.map { $0.marks.isEmpty ? $0.with(texture: nil) : $0 }
    }

    // MARK: - Right before a mark is drawn

    /// Whether it has to wait for its picture, or for the words that are said with it. The voice does not wait, and cannot begin before these either.
    func isTooEarly(for job: PenQueue.Job) -> Bool {
        if answer.isSearching { return true }
        let (reading, age) = (answer.reading, now().timeIntervalSince(answer.reading.start))
        func lacksWords(on screen: Int) -> Bool {
            if reading.unread.contains(screen), age < Reading.patience.words { return true }
            return reading.pages[screen] != nil && answer.queue.words(at: job.place) == nil
        }
        func isOnMenuBar(_ place: CGPoint, of screen: Int) -> Bool { reading.pages[screen].map { WordAim($0).isOnMenuBar(place.spot) } ?? false }
        switch job.kind {
        case let .mark(layer, index):
            guard let screen = screens.first(where: { $0.layer == layer }) else { return false }
            if reading.unseen.contains(screen.id), age < Reading.patience.picture { return true }
            if let drawn = screen.notes[index] { return drawn.sheet == nil && now().timeIntervalSince(drawn.sent) < DrawnNote.patience }
            guard screen.marks.indices.contains(index), !screen.controls.contains(index) else { return false }
            if case let .point(at, _, _) = screen.marks[index] { return isOnMenuBar(at, of: screen.id) && lacksWords(on: screen.id) }
            return screen.marks[index].mayBeAimed && lacksWords(on: screen.id)
        case let .point(target): return isOnMenuBar(target.place, of: target.number) && lacksWords(on: target.number)
        case .wipe: return false
        }
    }

    /// Moves a mark that nobody has seen yet to the words that are said with it. One on a known button is right already.
    func aim(_ index: Int, on screen: DrawnScreen, at place: Int) -> DrawnScreen {
        let aimed = aimed(index, on: screen, at: place)
        if aimed != screen { screens = screens.map { $0.layer == screen.layer ? aimed : $0 } }
        return aimed
    }

    /// The same without a change on the screen.
    func aimed(_ index: Int, on screen: DrawnScreen, at place: Int) -> DrawnScreen {
        guard !screen.controls.contains(index), screen.notes[index] == nil, let page = answer.reading.pages[screen.id], let words = answer.queue.words(at: place),
              let better = screen.marks[index].aimed(at: page, saying: words) else { return screen }
        return screen.replacing(index, with: better)
    }

    /// The same for a place in the menu bar that the companion points at.
    func aim(_ target: PointTarget, at place: Int) -> PointTarget {
        guard let page = answer.reading.pages[target.number], let words = answer.queue.words(at: place),
              let menu = WordAim(page).menu(for: target.place.spot, saying: target.label + " " + words) else { return target }
        return PointTarget(x: menu.midX, y: menu.midY, label: target.label, screen: target.screen)
    }
}

private extension PointTarget {
    var number: Int { screen ?? 1 }
    /// In pixels of its picture.
    var place: CGPoint { CGPoint(x: x, y: y) }
}
