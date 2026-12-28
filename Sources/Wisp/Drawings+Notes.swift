import CoreGraphics
import Foundation
import ImageIO
import os
import WispCanvas
import WispSketch
import WispVisuals

/// A mark that is more than a line: a spotlight, a bracket, or a part of the screen larger. For everybody who asks where the marks are it is the
/// frame around its area, so it comes with its words, makes room and goes like every other one. Its ink is on a sheet of its own.
struct DrawnNote: Equatable {
    /// An enlarged part needs a picture first. Whatever takes longer than this is left out, because the voice does not wait.
    static let patience: TimeInterval = 0.6

    let note: ScreenNote
    let sent: Date
    /// Nil while it is worked out.
    var sheet: ScreenSheet?
}

/// One that can be seen, or can be in a moment.
struct SeenNote: Equatable {
    let index: Int
    let sheet: ScreenSheet
    /// When the companion is there. Nil for at once.
    let start: Date?
}

extension Drawings {
    private nonisolated static let log = Logger(subsystem: "com.valen.wisp", category: "notes")

    func note(_ note: ScreenNote) {
        guard answer.isDrawing else { return }
        mark(note.frame, onScreen: note.screen, as: note)
    }

    /// Whether a spotlight has left everything around it dark. That is over soon after the voice, and Escape ends it before.
    var isDark: Bool { isDark(on: screens) }
    func isDark(on screens: [DrawnScreen]) -> Bool { screens.contains { $0.seenNotes.contains { $0.sheet.isDark } } }

    func lightUp() { screens = screens.map(\.withoutSpotlights) }

    /// Works out its sheet while its words wait.
    func workOut(_ index: Int, on id: Int) {
        guard let screen = screens.first(where: { $0.id == id }), let note = screen.notes[index]?.note else { return }
        let picture = answer.pictures.indices.contains(id - 1) ? answer.pictures[id - 1] : nil
        Task { [weak self] in
            let sheet = await Self.sheet(for: note, clearOf: screen.beside(index), on: screen, picture)
            // It may have gone meanwhile, and then its layer is another one.
            guard let self, self.screens.contains(where: { $0.layer == screen.layer && $0.left.contains(index) }) else { return }
            self.screens = self.screens.map { $0.layer == screen.layer ? $0.noting(index, on: sheet) : $0 }
            self.makeWay()
        }
    }

    /// Off the main thread. What a zoom shows is taken anew, because the picture for Claude has too few pixels for that.
    private nonisolated static func sheet(for note: ScreenNote, clearOf taken: [CGRect], on screen: DrawnScreen, _ picture: CapturedScreen?) async -> ScreenSheet {
        let size = screen.displayFrame.size
        let ground = ScreenGround(
            size: size, screenshot: CGSize(width: screen.picture.width, height: screen.picture.height), taken: taken, busy: { screen.texture?.reading(in: $0) ?? 0 },
            tint: { screen.texture?.tint(in: $0) ?? .coral }
        )
        guard let picture, let area = ScreenSheet.enlarged(by: note, on: ground) else { return ScreenSheet([note], on: ground, screen: screen.id) }
        let image = await part(area, of: picture, size)
        return ScreenSheet([note], on: ground, screen: screen.id) { _, _ in image }
    }

    private nonisolated static func part(_ area: CGRect, of picture: CapturedScreen, _ size: CGSize) async -> CGImage? {
        if let take = picture.takePart {
            do { return try await take(area) } catch {
                // Only what kind of failure it was. The picture that Claude got shows the same place.
                log.error("No sharp picture for a zoom: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
        guard let source = CGImageSourceCreateWithData(picture.image.jpeg as CFData, nil), let whole = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let scale = CGSize(width: CGFloat(whole.width) / size.width, height: CGFloat(whole.height) / size.height)
        return whole.cropping(to: CGRect(x: area.minX * scale.width, y: area.minY * scale.height, width: area.width * scale.width, height: area.height * scale.height))
    }
}

extension ScreenNote {
    /// What it is about, as the frame that everything else in the app knows.
    var frame: DrawCommand { .box(around: area, label: label, screen: screen) }
}

extension DrawnScreen {
    var seenNotes: [SeenNote] {
        seen.intersection(notes.keys).sorted().compactMap { index in
            notes[index]?.sheet.map { SeenNote(index: index, sheet: $0, start: cues.indices.contains(index) ? cues[index].pen?.start : nil) }
        }
    }

    /// The same marks with the ink of this one. One without a place is left out, and a bracket is the tint that every other area gets.
    func noting(_ index: Int, on sheet: ScreenSheet) -> DrawnScreen {
        var next = self
        guard !sheet.isEmpty else {
            guard notes[index]?.note.kind == .bracket else { return erasing([index]) }
            next.notes[index] = nil
            return next
        }
        next.notes[index]?.sheet = sheet
        return next
    }

    /// A screen that stays dark for hours is nothing that anybody means by "keep that there".
    var withoutSpotlights: DrawnScreen { erasing(Set(notes.filter { $0.value.note.kind == .spotlight }.keys)) }

    /// So long the notes that were there stay. When the light goes from one place to another, the screen does not get bright in between.
    func lingering(at now: Date) -> TimeInterval {
        func isLight(_ index: Int) -> Bool { notes[index]?.note.kind == .spotlight }
        guard notes.keys.contains(where: { isLight($0) && cues.indices.contains($0) && cues[$0].isGone }) else { return 0 }
        let next = seenNotes.filter { isLight($0.index) }.compactMap(\.start).max()
        return max(0, next?.timeIntervalSince(now) ?? 0)
    }

    /// How the companion draws the mark at this place. For a note it only flies to the label, and then all of it is there.
    @MainActor func staging(of index: Int) -> MarkStaging? {
        notes[index] == nil ? MarksLayer(screen: self).marks.staging(of: index) : notes[index]?.sheet?.staging
    }

    /// The marks that are there at the same time as this one, and those that are kept, in points from the top left corner.
    fileprivate func beside(_ index: Int) -> [CGRect] {
        let others = left.subtracting([index]).filter { !cues.indices.contains($0) || cues[$0].sentence == cues[index].sentence }
        return taken + others.compactMap { area(of: marks[$0]).map(fromTopLeft) } + others.compactMap { notes[$0]?.sheet }.flatMap(\.zones)
    }

    private func fromTopLeft(_ area: CGRect) -> CGRect {
        CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY, width: area.width, height: area.height)
    }
}
