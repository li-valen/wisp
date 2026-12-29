import AppKit
import LiveWatchCore
import WispCore
import WispHandsCore

/// Takes the pictures between two turns, unless a live view does it: see `TaskWatch`. A screen keeps the number that it had in the first
/// one, wherever the pointer goes: Claude's pixels and the list of controls count on it. Single pictures, as for every question, so macOS
/// shows no sign of sharing.
@MainActor
final class TaskCamera: PictureTaking {
    /// Where each screen is, and how large its newest picture was, by number. Never a picture itself: this outlives the answer.
    private(set) var screens: [CapturedScreen] = []
    /// The search for the displays. It takes longer than a picture, so one serves the whole answer.
    private var displays: Task<[Shot], Error>?
    private let camera: Camera

    init(camera: Camera) { self.camera = camera }

    func begin(with screens: [CapturedScreen]) -> [HandsPicture] {
        self.screens = screens.map(\.withoutPicture)
        displays = nil
        return Self.pictures(of: screens)
    }

    static func pictures(of screens: [CapturedScreen]) -> [HandsPicture] { screens.enumerated().map { picture(of: $1, number: $0 + 1) } }

    func getReady() {
        guard displays == nil else { return }
        displays = Task { [camera] in try await camera.find() }
    }

    var hasToHide: Bool { get async { await !camera.openLeftOut().isEmpty } }

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        let numbers = (screen.map { [$0] } ?? Array(screens.indices.map { $0 + 1 })).filter { screens.indices.contains($0 - 1) }
        getReady()
        let shots = try await camera.usableShots(from: displays)
        displays = Task { shots }
        var pictures: [HandsPicture] = []
        for number in numbers {
            let frame = screens[number - 1].displayFrame
            // Unplugged or moved: the numbers that Claude knows are not right any more.
            guard let shot = shots.first(where: { $0.displayFrame == frame }) else { throw ScreenCaptureError.noDisplay }
            let hasCursor = NSMouseInRect(camera.pointer(), frame, false)
            let label = ScreenCapture.label(number: number, of: screens.count, hasCursor: hasCursor)
            let taken = try await ScreenCapture.develop(shot, label: label, hasCursor: hasCursor)
            screens = screens.enumerated().map { $0 == number - 1 ? taken.withoutPicture : $1 }
            pictures += [Self.picture(of: taken, number: number)]
        }
        return pictures
    }

    func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture] {
        guard screens.indices.contains(screen - 1) else { return [] }
        getReady()
        let shots = try await camera.usableShots(from: displays)
        displays = Task { shots }
        let frame = screens[screen - 1].displayFrame
        guard let shot = shots.first(where: { $0.displayFrame == frame }) else { throw ScreenCaptureError.noDisplay }
        guard let picture = try await shot.takeWindow?(window) else { return [] }
        let label = ScreenCapture.label(number: screen, of: screens.count, hasCursor: false) + ", " + HandsPrompt.onlyWindow
        let only = Shot(displayFrame: frame, hidesWisp: true) { picture }
        let taken = try await ScreenCapture.develop(only, label: label, hasCursor: false)
        screens = screens.enumerated().map { $0 == screen - 1 ? taken.withoutPicture : $1 }
        return [Self.picture(of: taken, number: screen)]
    }

    func screens(with pictures: [HandsPicture]) -> [CapturedScreen] {
        screens.enumerated().map { index, screen in
            guard let picture = pictures.first(where: { $0.screen.number == index + 1 }) else { return screen }
            return CapturedScreen(image: ScreenImage(picture), displayFrame: screen.displayFrame, hasCursor: screen.hasCursor)
        }
    }

    private static func picture(of screen: CapturedScreen, number: Int) -> HandsPicture {
        HandsPicture(jpeg: screen.image.jpeg, label: screen.image.label, screen: frame(of: screen, number: number))
    }

    static func frame(of screen: CapturedScreen, number: Int) -> ScreenFrame {
        let (size, place) = (screen.image.size, QuartzSpace.flipped(screen.displayFrame, mainHeight: mainHeight))
        return ScreenFrame(number: number, pixelWidth: size.width, pixelHeight: size.height, frame: place)
    }

    /// Of the screen whose AppKit frame starts at zero, which is always the first one.
    static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
}

extension ScreenImage {
    init(_ picture: HandsPicture) {
        let size = PixelSize(width: picture.screen.pixelWidth, height: picture.screen.pixelHeight)
        self.init(jpeg: picture.jpeg, label: picture.label, size: size)
    }
}
