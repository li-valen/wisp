import AppKit
import WispCanvas
import WispCore

/// What the companion would have shown. While it is hidden, nothing flies to a place and says its name there, so the pen marks the place, also
/// with drawing off: nobody could see an answer that only points otherwise.
extension Drawings {
    /// In points. Something larger is a page or a list, and a ring around it would not say which place in it is meant.
    private static let largestControl = CGSize(width: 260, height: 60)
    /// As long as the companion stays there.
    private static let visit: Duration = .seconds(4)

    /// Marks the place that a point names, unless its screen is gone or never was there.
    func markPlace(of point: DrawCommand) {
        guard case let .point(at, label, number) = point, let screen = screens.first(where: { $0.id == number }),
              displays().contains(where: { $0.frame == screen.displayFrame }), let area = screen.area(of: point) else { return }
        let place = CGPoint(x: area.midX, y: area.midY)
        add(mark(for: place, label, on: screen), to: screen)
        // No companion has its label there, so the slip goes beside the mark, as with a numbered pin.
        handover.show(.step(number: 0, at: at, label: label, screen: number), at: area)
        makeWay()
        onMark?(place)
    }

    /// The same for a place on the desktop that no draw line names. It goes with the other marks.
    func markPlace(_ label: String, at place: CGPoint) {
        guard let screen = screens.first(where: { $0.id != DrawnScreen.ownNumber && $0.displayFrame.contains(place) }) else { return }
        add(mark(for: place, label, on: screen), to: screen)
    }

    private func add(_ mark: DrawCommand, to screen: DrawnScreen) { screens = screens.map { $0.id == screen.id ? $0.adding(mark) : $0 } }

    /// A ring around the control, if the list of the front window has one there. Around a guess it could cut through a word, so everywhere else it is a few
    /// strokes at the spot.
    private func mark(for place: CGPoint, _ label: String, on screen: DrawnScreen) -> DrawCommand {
        if let control = handover.control(place), control.width <= Self.largestControl.width, control.height <= Self.largestControl.height {
            return .circle(around: screen.inPixels(control), label: label, screen: screen.id)
        }
        return .point(at: screen.inPixels(CGRect(origin: place, size: .zero)).origin, label: label, screen: screen.id)
    }

    /// Frames a board that is open already. It is on a screen of its own that Claude knows nothing of, so the marks of an answer stay as they are.
    func pointOut(_ board: OpenBoard, _ label: String) {
        let middle = CGPoint(x: board.frame.midX, y: board.frame.midY)
        guard let display = displays().first(where: { $0.frame.contains(middle) }) else { return }
        let size = PixelSize(width: Int(display.frame.width), height: Int(display.frame.height))
        let blank = DrawnScreen(id: DrawnScreen.ownNumber, displayFrame: display.frame, picture: size)
        let framed = blank.adding(.box(around: blank.inPixels(board.frame), label: label, screen: blank.id))
        screens = screens.filter { $0.id != blank.id } + [framed]
        Task { [weak self, clock] in
            // Nothing cancels this. Whatever was shown since then is another one.
            do { try await clock.sleep(for: Self.visit) } catch { return }
            if let self { screens = screens.filter { $0 != framed } }
        }
    }
}

extension DrawnScreen {
    /// Claude counts its screens from 1.
    static let ownNumber = 1000

    /// A place on the desktop, in the pixels of the picture.
    func inPixels(_ area: CGRect) -> CGRect {
        let (across, down) = (CGFloat(picture.width) / displayFrame.width, CGFloat(picture.height) / displayFrame.height)
        return CGRect(
            x: (area.minX - displayFrame.minX) * across, y: (displayFrame.maxY - area.maxY) * down, width: area.width * across, height: area.height * down
        )
    }
}

// MARK: - The panel over them

extension Drawings {
    /// No picture shows the panel, so the pointer on it is on nothing.
    var isPointerOnPanel: Bool { panelFrame().map { NSMouseInRect(pointer(), $0, false) } ?? false }
    /// Not one that the panel covers.
    var boardAtPointer: OpenBoard? { isPointerOnPanel ? nil : boards.last { $0.frame.contains(pointer()) } }
}
