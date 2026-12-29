import CoreGraphics
import OSLog
import WispCore
import WispHandsCore

/// Where is this now? For a mark whose window was scrolled, moved or changed.
///
/// It looks for the control by its kind and name, and then for the words that were marked, on one new picture that is read on this Mac. Nothing is sent. What is
/// there twice is not found: a mark on the wrong thing is worse than none.
@MainActor
struct MarkFinder {
    /// What a mark is on. With neither of the two it is never found.
    struct Thing: Equatable, Sendable {
        var control: NamedControl?
        var words = ""
    }

    private static let log = Logger(subsystem: "com.valen.wisp", category: "marks")

    /// The controls of the window in front.
    let controls: () async throws -> ElementList
    /// One picture of the display with this frame, without Wisp's own windows and without the pointer. Nil if there is no such display.
    let picture: (CGRect) async throws -> ScreenImage?
    /// Nil where nothing can read. Then only controls are found.
    let reader: Drawings.Reader?
    /// Of the first display: controls have their places from its top left corner.
    var mainHeight: () -> CGFloat = { TaskCamera.mainHeight }

    /// In AppKit global coordinates. Nil if it is not to be seen on this display, or more than once.
    func place(of thing: Thing, on display: CGRect) async -> CGRect? { await places(of: [thing], on: display)[0] }

    /// The same for several marks at once, in their order. The controls are read once, and a picture is only taken for what is not among them.
    func places(of things: [Thing], on display: CGRect) async -> [CGRect?] {
        let known = await places(ofControls: things, on: display)
        let isLeft = zip(things, known).contains { thing, place in place == nil && !thing.words.isEmpty }
        guard isLeft, !Task.isCancelled, let page = await page(of: display) else { return known }
        return zip(things, known).map { thing, place in place ?? page.onlyPlace(of: thing.words).map { Self.onDesktop($0, of: page, on: display) } }
    }

    private func places(ofControls things: [Thing], on display: CGRect) async -> [CGRect?] {
        guard things.contains(where: { $0.control != nil }) else { return things.map { _ in nil } }
        let list: ElementList
        do { list = try await controls() } catch {
            if !(error is CancellationError) { Self.log.error("The controls could not be read: \(error.localizedDescription, privacy: .public)") }
            return things.map { _ in nil }
        }
        return things.map { thing in
            let found = thing.control?.find(in: list).map { QuartzSpace.flipped($0.frame, mainHeight: mainHeight()) }
            return found.flatMap { display.contains(CGPoint(x: $0.midX, y: $0.midY)) ? $0 : nil }
        }
    }

    private func page(of display: CGRect) async -> ReadPage? {
        guard let reader else { return nil }
        do {
            guard let picture = try await picture(display), !Task.isCancelled else { return nil }
            return await Task.detached(priority: .userInitiated) { reader(picture) }.value
        } catch {
            if !(error is CancellationError) { Self.log.error("No picture to look for a mark on: \(error.localizedDescription, privacy: .public)") }
            return nil
        }
    }

    private static func onDesktop(_ place: CGRect, of page: ReadPage, on display: CGRect) -> CGRect {
        let (across, down) = (display.width / page.size.width, display.height / page.size.height)
        return CGRect(x: display.minX + place.minX * across, y: display.maxY - place.maxY * down, width: place.width * across, height: place.height * down)
    }
}

extension AppState {
    /// For whoever wants to draw a mark anew. It asks no one but this Mac, and knows nothing of a task.
    var markFinder: MarkFinder {
        MarkFinder(controls: { [hands] in try await hands.controlsInFront() }, picture: { [camera] in try await camera.picture(of: $0) }, reader: drawings.reader)
    }
}

extension Camera {
    /// One display as it is now, without the pointer. Nil if there is none with this frame.
    func picture(of display: CGRect) async throws -> ScreenImage? {
        guard let shot = try await find().first(where: { $0.displayFrame == display }) else { return nil }
        return try await ScreenCapture.develop(shot.withoutPointer?() ?? shot, label: "", hasCursor: false).image
    }
}
