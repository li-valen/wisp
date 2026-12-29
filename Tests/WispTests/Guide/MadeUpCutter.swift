import CoreGraphics
import Foundation
import os
import WispCore
import WispHandsCore
import WispHandsFakes
@testable import Wisp

/// An app that cuts films, on a Mac that is made up: a menu in the menu bar, a menu in that, a window with something to drag and to type, and a place to go wrong.
/// The person uses it with `clicks`, `drags` and `types`, and the guide sees no more of that than on a real Mac.
final class MadeUpCutter: NotedHands, @unchecked Sendable {
    typealias App = WispHandsCore.FrontApp

    enum Place { case editing, fileMenu, exportMenu, exporting, preview, saved }

    struct Scene {
        var place = Place.editing, length = 1.0, name = "", isInName = false, isMessagesInFront = false, isButtonDown = false
        /// Its sheet takes a while, see `sheetComes`. And whether the menu says that there will be one.
        var isSlow = false, hasDots = false
        /// How far the window was moved, and how far the page in it was scrolled.
        var moved = CGVector.zero, scrolled: CGFloat = 0
        var changedAt: ContinuousClock.Instant?, touchedAt: ContinuousClock.Instant?
    }

    /// From the top left corner of the display, as somebody would measure it.
    enum Layout {
        static let file = CGRect(x: 116, y: 4, width: 38, height: 25)
        static let window = CGRect(x: 160, y: 90, width: 1180, height: 800)
        static let export = CGRect(x: 104, y: 92, width: 220, height: 26), gif = CGRect(x: 326, y: 118, width: 160, height: 26), movie = CGRect(x: 326, y: 92, width: 160, height: 26)
        static let sheet = CGRect(x: 490, y: 230, width: 540, height: 360)
        static let track = CGRect(x: 530, y: 330, width: 460, height: 44)
        static let name = CGRect(x: 610, y: 420, width: 300, height: 28)
        static let preview = CGRect(x: 530, y: 530, width: 100, height: 32), cancel = CGRect(x: 780, y: 530, width: 100, height: 32), next = CGRect(x: 895, y: 530, width: 100, height: 32)
        static let close = CGRect(x: 930, y: 640, width: 90, height: 30), done = CGRect(x: 720, y: 470, width: 90, height: 30)
        /// At the right end of what was not cut off yet.
        static func handle(_ length: Double) -> CGRect { CGRect(x: track.minX + track.width * length - 9, y: track.minY - 4, width: 18, height: track.height + 8) }
    }

    let scene = OSAllocatedUnfairLock(initialState: Scene())
    /// Where clicks are handed on, as macOS does it for other apps.
    @MainActor private(set) var listener: ((OutsideClick) -> Void)?
    private let top: CGFloat
    private var looksTaken = OSAllocatedUnfairLock(initialState: 0)

    @MainActor init(isOnMonitor: Bool = false) {
        display = (isOnMonitor ? TwoDisplays.monitor : TwoDisplays.laptop).frame
        top = QuartzSpace.flipped(display, mainHeight: TaskCamera.mainHeight).minY
        super.init()
    }
    private let display: CGRect

    var now: Scene { scene.withLock { $0 } }
    /// How often its controls were read.
    var lists: Int { looksTaken.withLock { $0 } }

    @MainActor var hearing: ClickHearing {
        ClickHearing(
            follow: { [weak self] act in self?.listener = act; return "clicks" }, unfollow: { [weak self] _ in self?.listener = nil }, isButtonDown: { [weak self] in self?.now.isButtonDown == true },
            isOfAnother: { [weak self] _, app in app == 100 && self?.now.isMessagesInFront == true }
        )
    }

    // MARK: What the person does

    private func change(_ act: (inout Scene) -> Void) {
        scene.withLock { scene in
            act(&scene)
            (scene.changedAt, scene.touchedAt) = (.now, .now)
        }
    }

    @MainActor func desktop(_ point: CGPoint) -> CGPoint { CGPoint(x: display.minX + point.x, y: display.maxY - point.y) }

    @MainActor private func presses(_ point: CGPoint, isDown: Bool, count: Int = 1) {
        scene.withLock { ($0.touchedAt, $0.isButtonDown) = (.now, isDown) }
        listener?(OutsideClick(isDown: isDown, place: desktop(point), count: count, isRight: false))
    }

    /// Presses and lets go in the middle of it.
    @MainActor func clicks(_ place: CGRect) async throws {
        let point = CGPoint(x: place.midX, y: place.midY)
        presses(point, isDown: true)
        if place == Layout.file, !now.isMessagesInFront { change { $0.place = .fileMenu } }
        try await Task.sleep(for: .milliseconds(30))
        presses(point, isDown: false)
        change { if !$0.isMessagesInFront { $0 = Self.after(place, $0) } }
    }

    /// Without a click. That is enough for the next menu.
    func pointsAtExport() { change { $0.place = .exportMenu } }

    private static func after(_ place: CGRect, _ scene: Scene) -> Scene {
        var next = scene
        next.isInName = place == Layout.name
        switch (scene.place, place) {
        case (.fileMenu, Layout.export): next.place = .exportMenu
        case (.exportMenu, Layout.gif): next.place = scene.isSlow ? .editing : .exporting
        case (.exportMenu, Layout.movie): next.place = .preview
        case (.exporting, Layout.preview): next.place = .preview
        case (.exporting, Layout.next): next.place = .saved
        case (.exporting, Layout.cancel), (.saved, Layout.done): next.place = .editing
        case (.preview, Layout.close): next.place = .exporting
        case (.fileMenu, Layout.file): break
        case (.fileMenu, _), (.exportMenu, _): next.place = .editing
        default: break
        }
        return next
    }

    /// The handle, to where this much of the film is left.
    @MainActor func drags(to length: Double) async throws {
        let (from, to) = (Layout.handle(now.length), Layout.handle(length))
        presses(CGPoint(x: from.midX, y: from.midY), isDown: true)
        try await Task.sleep(for: .milliseconds(40))
        change { $0.length = length }
        presses(CGPoint(x: to.midX, y: to.midY), isDown: false)
    }

    func types(_ text: String) { change { $0.name += text } }
    /// By itself, long after the click.
    func sheetComes() { scene.withLock { ($0.place, $0.changedAt) = (.exporting, .now) } }
    func goesToMessages(_ isThere: Bool = true) { change { $0.isMessagesInFront = isThere } }
    func movesWindow(by way: CGVector) { change { $0.moved = way } }

    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        Aim(point: CGPoint(x: 400, y: top + 130), label: "GIF", context: ActionContext(app: App(name: "Cutter", bundleID: "com.example.cutter", window: "Beach", pid: 100, windowNumber: 7), kind: .item, name: "GIF"))
    }

    /// What a step of Wisp's own changes.
    nonisolated(unsafe) var onDone: () -> Void = {}
    override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        let effect = try await super.perform(command, aim: aim, through: gate)
        onDone()
        return effect
    }

    // MARK: What the guide sees

    var windows: [DeskWindow] {
        let scene = now
        func window(_ number: UInt32, _ process: Int32, _ frame: CGRect) -> DeskWindow {
            DeskWindow(number: number, process: process, frame: CGRect(x: display.minX + frame.minX, y: display.maxY - frame.maxY, width: frame.width, height: frame.height))
        }
        let own = window(7, 100, Layout.window.offsetBy(dx: scene.moved.dx, dy: scene.moved.dy))
        return scene.isMessagesInFront ? [window(8, 200, CGRect(x: 60, y: 60, width: 1300, height: 860)), own] : [own]
    }

    override func read() async throws -> ElementList {
        looksTaken.withLock { $0 += 1 }
        let scene = now
        guard !scene.isMessagesInFront else { return ElementList(app: App(name: "Messages", bundleID: "com.apple.MobileSMS", window: "Anna", pid: 200, windowNumber: 8), elements: []) }
        let app = App(name: "Cutter", bundleID: "com.example.cutter", window: "Beach", pid: 100, windowNumber: 7)
        return ElementList(app: app, elements: elements(of: scene).enumerated().map { index, item in
            let place = item.isOnTop ? item.place : item.place.offsetBy(dx: scene.moved.dx, dy: scene.moved.dy)
            return ScreenElement(
                id: ElementID(index + 1), kind: item.kind, name: item.name, value: item.value, states: item.states,
                frame: CGRect(x: display.minX + place.minX, y: top + place.minY, width: place.width, height: place.height), isOnTop: item.isOnTop
            )
        })
    }

    private struct Item { let kind: ElementKind, name: String, place: CGRect; var value: String?, states: Set<ElementState> = [], isOnTop = false }

    private func elements(of scene: Scene) -> [Item] {
        func menu(_ names: [String], beside first: CGRect, at index: Int) -> [Item] {
            names.enumerated().map { Item(kind: .item, name: $1, place: first.offsetBy(dx: 0, dy: CGFloat($0 - index) * 26), isOnTop: true) }
        }
        let tools = [Item(kind: .button, name: "Import", place: CGRect(x: 180, y: 104, width: 80, height: 28)), Item(kind: .button, name: "Titles", place: CGRect(x: 270, y: 104, width: 80, height: 28))]
        let file = menu(["New Film", "Open…", "Export To", "Close"], beside: Layout.export, at: 2)
        switch scene.place {
        case .editing: return tools
        case .fileMenu: return file + tools
        case .exportMenu: return file + menu(["Movie", scene.hasDots ? "GIF…" : "GIF", "Sound"], beside: Layout.gif, at: 1) + tools
        case .exporting:
            return [
                Item(kind: .field, name: "Name", place: Layout.name, value: scene.name.isEmpty ? nil : scene.name, states: scene.isInName ? [.focused] : [], isOnTop: true),
                Item(kind: .button, name: "Preview", place: Layout.preview, isOnTop: true), Item(kind: .button, name: "Cancel", place: Layout.cancel, isOnTop: true),
                Item(kind: .button, name: "Next", place: Layout.next, isOnTop: true),
            ]
        case .preview: return [Item(kind: .button, name: "Close", place: Layout.close, isOnTop: true)]
        case .saved: return [Item(kind: .button, name: "Done", place: Layout.done, isOnTop: true)]
        }
    }

    override func inFront() -> App? { nil }
    @MainActor override var tools: HandsTools { super.tools.with(settling: CutterEvents(scene: scene)).lookingAfter(scene) }
}

/// What the app says about itself: when something has changed, and never what.
private struct CutterEvents: ScreenSettling {
    let scene: OSAllocatedUnfairLock<MadeUpCutter.Scene>
    func begin() async {}
    func settle(_ moment: SettleMoment) async throws {}
    func lastChange() async -> ContinuousClock.Instant? { scene.withLock { $0.changedAt } }
    func end() async {}
}

private extension HandsTools {
    func lookingAfter(_ scene: OSAllocatedUnfairLock<MadeUpCutter.Scene>) -> HandsTools {
        let since: @Sendable () -> Duration = { scene.withLock { $0.touchedAt }?.duration(to: .now) ?? .seconds(1_000_000) }
        let person = Person(quiet: since, sinceInput: since, sinceScroll: { .seconds(1_000_000) }, sinceSwitch: since, clipboard: { 0 })
        return HandsTools(listing: listing, hands: hands, settling: settling, watcher: watcher, poster: poster, person: person)
    }
}
