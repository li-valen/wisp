import CoreGraphics
import LiveWatchCore
import os
import ReflexCore
import ScreenCaptureKit
import WispHands
import WispHandsCore

/// The Mac for the programs of Claude's: finds the part of the window that they work in, has live pictures of it taken, listens for the person's mouse, and asks
/// the page itself where that is possible.
public struct MacReflexes: ReflexOpening {
    /// Whether Wisp may look at the screen. Must not make macOS ask.
    private let isAllowed: @Sendable () -> Bool
    /// Where the slip with the Stop button hangs, in Quartz points.
    private let closed: @MainActor @Sendable () -> [CGRect]
    /// What macOS knows about the displays, asked while Claude still writes: that takes some 40 ms.
    private let content = OSAllocatedUnfairLock<Task<SCShareableContent?, Never>?>(initialState: nil)

    public init(isAllowed: @escaping @Sendable () -> Bool = CGPreflightScreenCaptureAccess, closed: @escaping @MainActor @Sendable () -> [CGRect] = { [] }) {
        (self.isAllowed, self.closed) = (isAllowed, closed)
    }

    /// All of it: what a task gets.
    public static func running(shelf: any SolverKeeping, engines: any EngineOpening, closed: @escaping @MainActor @Sendable () -> [CGRect]) -> any ReflexRunning {
        Reflexes(opener: MacReflexes(closed: closed), reader: PictureReader(VisionReader()), clock: HostClock(), shelf: shelf, engines: engines)
    }

    public func getReady() {
        guard isAllowed() else { return }
        content.withLock { $0 = Self.ask() }
    }

    private static func ask() -> Task<SCShareableContent?, Never> {
        Task.detached(priority: .userInitiated) {
            // Without it there is none, and whoever needs it says so.
            try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
    }

    public func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene {
        guard isAllowed() else { throw ReflexRefusal.noPictures }
        let asked = content.withLock { asked in
            defer { asked = nil }
            return asked ?? Self.ask()
        }
        guard let window = await ReflexWindow.find(place.app) else { throw ReflexRefusal.notInFront }
        if window.hasMoved(since: place.app.frame) { throw ReflexRefusal.moved }
        if let trouble = window.surroundings().refusal { throw trouble }
        let display = LiveDisplay(id: 0, pixelWidth: place.screen.pixelWidth, pixelHeight: place.screen.pixelHeight, frame: place.screen.frame)
        guard let area = display.pixels(of: window.area), let content = try await ScreenCall.answer(within: .seconds(3), { await asked.value }) else { throw ReflexRefusal.noPictures }
        let closed = await closed(), pointer = CGEvent(source: nil)?.location
        guard let tap = ReflexTap(in: window.frame, onMove: way.onTheirMouse) else { throw ReflexRefusal.noPictures }
        let eyes = ReflexStream(area: area)
        do { try await eyes.start(content, at: display.place(of: area)) } catch {
            tap.stop()
            throw error
        }
        let others = Self.others(window, place, way)
        return ReflexScene(
            area: area, eyes: eyes, others: others, closed: closed, pointer: pointer,
            around: { eyes.hasEnded ? ReflexSurroundings(refusal: .noPictures) : window.surroundings() }, reaches: window.reaches,
            hasLeft: { await window.hasLeft(place.app) },
            close: {
                tap.stop()
                others.close()
                await eyes.stop()
            }
        )
    }

    /// The page itself, and where there is none, or it says nothing, the list of controls.
    private static func others(_ window: ReflexWindow, _ place: ReflexPlace, _ way: ReflexWay) -> AskedAgain {
        let gaze = window.page.map { PageGaze($0) }, view = window.page?.view ?? window.area, clock = HostClock()
        let words = WindowWords(screen: place.screen)
        return AskedAgain(clock: clock) {
            if let sight = gaze?.look() { return words.words(in: sight, view) }
            // Chromium tells of a change only after 150 ms, so its list is no help in something fast.
            guard gaze == nil else { return nil }
            return way.listNow(within: 0.3).map(words.words)
        }
    }
}

/// Turns what a page or an app says about itself into pixels of Claude's picture.
struct WindowWords {
    let screen: ScreenFrame

    func words(in sight: PageSight, _ view: CGRect) -> [SeenWords] {
        sight.things.compactMap { thing in
            guard [.press, .text, .tile, .area].contains(thing.kind), !thing.words.isEmpty, !thing.isDimmed else { return nil }
            return box(sight.place(of: thing, in: view)).map { SeenWords(thing.words, $0, isButton: thing.isPressable) }
        }
    }

    func words(in list: ElementList) -> [SeenWords] {
        let texts: Set<ElementKind> = [.field, .search, .area, .combo, .password]
        return list.elements.compactMap { element in
            guard !texts.contains(element.kind), !element.name.isEmpty, !element.states.contains(.dimmed) else { return nil }
            return box(element.frame).map { SeenWords(element.name, $0, isButton: true) }
        }
    }

    private func box(_ place: CGRect) -> PixelRect? {
        let across = Double(screen.pixelWidth) / screen.frame.width, down = Double(screen.pixelHeight) / screen.frame.height
        let (left, top) = (((place.minX - screen.frame.minX) * across).rounded(), ((place.minY - screen.frame.minY) * down).rounded())
        guard [left, top, place.width, place.height].allSatisfy({ $0.isFinite && abs($0) < 1e6 }) else { return nil }
        return PixelRect(x: Int(left), y: Int(top), width: max(1, Int((place.width * across).rounded())), height: max(1, Int((place.height * down).rounded())))
    }
}
