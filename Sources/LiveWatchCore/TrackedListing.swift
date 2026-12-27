import CoreGraphics
import WispHandsCore

/// HANDS.md's element list, for a screen that moves while Claude writes.
///
/// A pixel belongs to the picture Claude has. It is moved along with what it shows there, or left alone if that cannot be
/// found: a canvas or a game looks different and still has to be clicked. It is refused in two cases: the whole display is gone
/// or lies elsewhere now, or it was on a control of the list and another one is in its place, such as a button of a dialog that
/// has come up. An element goes by its number, which the listing looks up itself. Here it is only refused if the app has given
/// the number to another thing with the same name since.
public struct TrackedListing: ElementListing {
    /// How much around a pixel has to look the same, in pixels of the picture. About a short word or a small button.
    private static let patch = (width: 48, height: 24)
    /// A control of the list is looked for as a whole, because its middle is often plain. Not one larger than this, such as a
    /// wide row with a picture: something in it may well have changed.
    private static let largestControl = (width: 800, height: 80)

    let listing: any ElementListing
    let told = ToldElements()
    private let sent: any SentPictures
    private let frames: any LiveFrames

    public init(listing: any ElementListing, sent: any SentPictures, frames: any LiveFrames) {
        self.listing = listing
        self.sent = sent
        self.frames = frames
    }

    public func begin() async {
        await told.forget()
        await listing.begin()
    }

    /// The task is over. Neither lists nor pictures are kept.
    public func forget() async { await told.forget() }

    public func inFront() async -> FrontApp? { await listing.inFront() }
    public func judges(_ asksBeforeRisky: Bool) async { await listing.judges(asksBeforeRisky) }

    public func read() async throws -> ElementList {
        let list = try await looking { try await listing.read() }
        await told.note(list)
        return list
    }

    /// Reads a list, and keeps how the screen looked for when Claude gets it. `isNew`: for a task that has yet to begin.
    func looking(isNew: Bool = false, _ read: () async throws -> ElementList) async throws -> ElementList {
        let before = looks()
        let list = try await read()
        // If the screen changed meanwhile, no picture is sure to show what was read.
        let after = looks().filter { look in before.contains { $0.display == look.display && $0.serial == look.serial } }
        await told.keep(list, looks: after, isNew: isNew)
        return list
    }

    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        let targets = command.targets
        var followed: [Followed] = []
        for target in targets {
            if case let .element(id) = target, await told.wasRenamed(id) { throw HandsFailure.gone }
            followed.append(try await follow(target, on: screens))
        }
        let aim = try await listing.aim(command.aimed(at: followed.map(\.target)), on: screens)
        // What is under the other end of a drag, the listing does not say.
        if let place = followed.first?.lost, await told.isReplaced(at: place, by: aim.context) { throw HandsFailure.gone }
        for (target, point) in zip(targets, [aim.point, aim.end]) {
            guard case let .element(id) = target, let point else { continue }
            let isSame = try await told.stillMeans(id, at: point, frames: frames) { [listing] in try await listing.read() }
            guard isSame else { throw HandsFailure.gone }
        }
        return aim
    }

    private func looks() -> [ScreenGlance] {
        frames.displays.compactMap { frames.newest(of: $0.id) }.map(ScreenGlance.init)
    }

    // MARK: - Pixels

    private struct Followed {
        let target: HandTarget
        /// Where on the desktop the thing was, if it is not there any more and was not found.
        var lost: CGPoint?
    }

    private enum Sight {
        /// There are no pictures to look at.
        case unknown
        case unmoved, lost
        /// On the desktop.
        case moved(CGPoint)
    }

    private func follow(_ target: HandTarget, on screens: [ScreenFrame]) async throws -> Followed {
        guard case let .pixel(pixel) = target, let picture = await sent.picture(number: pixel.screen),
              let named = picture.screen.point(of: pixel) else { return Followed(target: target) }
        // Unplugged, or the displays were arranged anew: macOS would click whatever lies at the nearest edge. While the feed is
        // off, nothing is known about that.
        let displays = frames.displays
        guard displays.isEmpty || displays.contains(where: picture.isStillInPlace) else { throw HandsFailure.gone }
        let sight = sight(of: patch(around: pixel, of: await told.control(at: named), in: picture), pixel, in: picture)
        let (now, lost): (CGPoint, CGPoint?) = switch sight {
        case .unknown, .unmoved: (named, nil)
        case .lost: (named, named)
        case let .moved(place): (place, nil)
        }
        // Only the listing's own screens mean something to it, and a part of a screen is none of them.
        if now == named, screens.contains(picture.screen) { return Followed(target: target, lost: lost) }
        guard let new = screens.lazy.compactMap({ $0.pixel(of: now) }).first else { return Followed(target: target) }
        return Followed(target: .pixel(new), lost: lost)
    }

    /// What to look for, in pixels of the picture. `control` is what the list says is there.
    private func patch(around pixel: PicturePixel, of control: ScreenElement?, in picture: SentPicture) -> PixelRect {
        let (x, y) = (Int(pixel.x.rounded(.down)), Int(pixel.y.rounded(.down)))
        let usual = PixelRect(
            x: x - Self.patch.width / 2, y: y - Self.patch.height / 2, width: Self.patch.width, height: Self.patch.height
        )
        guard let control, let display = frames.displays.first(where: { $0.id == picture.display }),
              let place = display.pixels(of: control.frame), place.width <= Self.largestControl.width,
              place.height <= Self.largestControl.height, place.area > usual.area else { return usual }
        return PixelRect(x: place.x - picture.part.x, y: place.y - picture.part.y, width: place.width, height: place.height)
    }

    /// What has become of that patch, and so of the pixel in it.
    private func sight(of patch: PixelRect, _ pixel: PicturePixel, in picture: SentPicture) -> Sight {
        guard let now = frames.newest(of: picture.display) else { return .unknown }
        let corner = PatchMove(right: picture.part.x, down: picture.part.y)
        guard let search = PatchSearch(for: patch, of: picture.gray, at: corner),
              case let .found(right, down) = search.place(in: now.gray) else { return .lost }
        if (right, down) == (0, 0) { return .unmoved }
        let (x, y) = (Int(pixel.x.rounded(.down)) + corner.right + right, Int(pixel.y.rounded(.down)) + corner.down + down)
        let area = now.display.place(of: PixelRect(x: x, y: y, width: 1, height: 1))
        return .moved(CGPoint(x: area.midX, y: area.midY))
    }
}

private extension SentPicture {
    /// Whether this is its display, with the size and place it had for the picture: a pixel of one is a pixel of the other.
    func isStillInPlace(on now: LiveDisplay) -> Bool {
        let place = now.place(of: part)
        let hair = 0.01
        return now.id == display && screen.pixelWidth == part.width && screen.pixelHeight == part.height
            && gray.width == part.width && gray.height == part.height && now.bounds.contains(part)
            && abs(place.minX - screen.frame.minX) < hair && abs(place.minY - screen.frame.minY) < hair
            && abs(place.width - screen.frame.width) < hair && abs(place.height - screen.frame.height) < hair
    }
}

private extension HandCommand {
    /// In the order of `Aim.point` and `Aim.end`.
    var targets: [HandTarget] {
        switch self {
        case let .click(target, _): return [target]
        case let .type(_, target?): return [target]
        case let .scroll(_, _, target?): return [target]
        case let .drag(from, to): return [from, to]
        case .type, .scroll, .key, .open, .wait, .menu, .focus, .done: return []
        }
    }

    /// The same command with other targets, as many as it has.
    func aimed(at targets: [HandTarget]) -> HandCommand {
        switch self {
        case let .click(_, kind): return .click(targets[0], kind)
        case let .type(text, _?): return .type(text: text, into: targets[0])
        case let .scroll(direction, steps, _?): return .scroll(direction, steps: steps, at: targets[0])
        case .drag: return .drag(from: targets[0], to: targets[1])
        case .type, .scroll, .key, .open, .wait, .menu, .focus, .done: return self
        }
    }
}
