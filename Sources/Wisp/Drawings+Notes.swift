import CoreGraphics
import ImageIO
import os
import WispCanvas
import WispSketch
import WispVisuals

/// Notes over a screen that are more than a line: a spotlight, a bracket, a part of it larger. They come and go with the marks.
extension Drawings {
    private nonisolated static let log = Logger(subsystem: "com.valen.wisp", category: "notes")

    func note(_ note: ScreenNote) {
        guard answer.isDrawing, let screen = screens.first(where: { $0.id == note.screen }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: note.frame) else { return }
        let noted = screen.adding(note)
        screens = screens.map { $0.id == note.screen ? noted : $0 }
        answer.hasDrawn = true
        handover.show(note.frame, at: area)
        lookAway()
        makeWay()
        onMark?(CGPoint(x: area.midX, y: area.midY))
        let owner = answer.id, picture = answer.pictures.indices.contains(note.screen - 1) ? answer.pictures[note.screen - 1] : nil
        Task { [weak self] in
            let sheet = await Self.sheet(for: noted, picture)
            // A note after this one brings a sheet with both.
            guard let self, self.answer.id == owner, self.screens.first(where: { $0.id == noted.id })?.notes == noted.notes else { return }
            self.screens = self.screens.map { $0.id == noted.id ? $0.with(noteSheet: sheet) : $0 }
            self.makeWay()
        }
    }

    /// Off the main thread. What a zoom shows is taken anew, because the picture for Claude has too few pixels for that.
    private nonisolated static func sheet(for screen: DrawnScreen, _ picture: CapturedScreen?) async -> ScreenSheet {
        let size = screen.displayFrame.size, taken = screen.marks.compactMap(screen.area).map { screen.onScreen($0) }
        let ground = ScreenGround(
            size: size, screenshot: CGSize(width: screen.picture.width, height: screen.picture.height), taken: taken, busy: { screen.texture?.reading(in: $0) ?? 0 }
        )
        let plain = ScreenSheet(screen.notes, on: ground, screen: screen.id)
        guard let picture else { return plain }
        var parts: [(area: CGRect, image: CGImage)] = []
        for area in plain.unseen.compactMap({ ScreenSheet.enlarged(by: $0, on: ground) }) {
            if let image = await part(area, of: picture, size) { parts.append((area, image)) }
        }
        return parts.isEmpty ? plain : ScreenSheet(screen.notes, on: ground, screen: screen.id) { _, area in parts.first { $0.area == area }?.image }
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

private extension DrawnScreen {
    /// From the desktop to points of this screen, from its top left corner.
    func onScreen(_ area: CGRect) -> CGRect {
        CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY, width: area.width, height: area.height)
    }
}
