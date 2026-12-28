import AppKit
import WispCanvas
import WispCore

/// What the companion would have shown. While it is hidden, nothing flies to a place and says its name there, so the pen marks the place, also
/// with drawing off: nobody could see an answer that only points otherwise.
extension Drawings {
    /// As long as the companion stays there.
    private static let visit: Duration = .seconds(4)

    /// Marks the place that a point names, unless its screen is gone or never was there. Like every other mark it can be kept and cleared.
    func markPlace(of point: DrawCommand) {
        guard case let .point(at, label, number) = point, let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: point) else { return }
        let place = CGPoint(x: area.midX, y: area.midY)
        guard !screen.lostGround.contains(where: { $0.contains(place) }) else { return }
        put(screen.marking(point, by: keeper.fit()), on: screen)
        // No companion has its label there, so the slip goes beside the mark, as with a numbered pin.
        handover.show(.step(number: 0, at: at, label: label, screen: number), at: area)
        makeWay()
        onMark?(place)
    }

    /// The same for a place on the desktop that no draw line names. It goes with the other marks.
    func markPlace(_ label: String, at place: CGPoint) {
        guard let screen = screens.first(where: { $0.displayFrame.contains(place) }) else { return }
        let point = DrawCommand.point(at: screen.inPicture(CGRect(origin: place, size: .zero)).origin, label: label, screen: screen.id)
        put(screen.marking(point.fitted(to: keeper.fit(), on: screens), by: keeper.fit()), on: screen)
    }

    /// Frames the sheet of a board that is open already.
    func pointOut(_ board: OpenBoard, _ label: String) {
        let sheet = board.sheet, middle = CGPoint(x: sheet.midX, y: sheet.midY)
        guard let display = displays().first(where: { $0.frame.contains(middle) }) else { return }
        let size = PixelSize(width: Int(display.frame.width), height: Int(display.frame.height))
        let blank = DrawnScreen(id: 1, displayFrame: display.frame, picture: size)
        let framed = blank.adding(.box(around: blank.inPicture(sheet), label: label, screen: blank.id))
        outline = framed
        Task { [weak self, clock] in
            // Nothing cancels this. Whatever was pointed out since then is another one.
            do { try await clock.sleep(for: Self.visit) } catch { return }
            if let self, outline == framed { outline = nil }
        }
    }
}

// MARK: - The panel over them

extension Drawings {
    /// No picture shows the panel, so the pointer on it is on nothing.
    var isPointerOnPanel: Bool { panelFrame().map { NSMouseInRect(pointer(), $0, false) } ?? false }
    /// Not one that the panel covers.
    var boardAtPointer: OpenBoard? { isPointerOnPanel ? nil : boards.last { $0.frame.contains(pointer()) } }
}
