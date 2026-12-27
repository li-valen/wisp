import CoreGraphics
import WispHandsCore

/// HANDS.md's element list, for a screen that moves while Claude writes.
///
/// A pixel belongs to the picture Claude has. It is moved along with what it shows there, or left alone if that cannot be
/// found: a place is corrected, never refused, unless the whole display is gone or lies elsewhere now. An element goes by its
/// number, which the listing looks up itself. Here it is only refused if the app has given the number to another thing with
/// the same name since.
public struct TrackedListing: ElementListing {
    /// How much around a pixel has to look the same, in pixels of the picture. About a short word or a small button.
    private static let patch = (width: 48, height: 24)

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
        var followed: [HandTarget] = []
        for target in targets {
            if case let .element(id) = target, await told.wasRenamed(id) { throw HandsFailure.gone }
            followed.append(try await follow(target, on: screens))
        }
        let aim = try await listing.aim(command.aimed(at: followed), on: screens)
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

    private func follow(_ target: HandTarget, on screens: [ScreenFrame]) async throws -> HandTarget {
        guard case let .pixel(pixel) = target, let picture = await sent.picture(number: pixel.screen),
              let named = picture.screen.point(of: pixel) else { return target }
        // Unplugged, or the displays were arranged anew: macOS would click whatever lies at the nearest edge. While the feed is
        // off, nothing is known about that.
        let displays = frames.displays
        guard displays.isEmpty || displays.contains(where: picture.isStillInPlace) else { throw HandsFailure.gone }
        let moved = place(of: pixel, in: picture)
        // Only the listing's own screens mean something to it, and a part of a screen is none of them.
        if moved == nil, screens.contains(picture.screen) { return target }
        guard let now = screens.lazy.compactMap({ $0.pixel(of: moved ?? named) }).first else { return target }
        return .pixel(now)
    }

    /// Where on the desktop the thing under the pixel is now. Nil if it has not moved, or is lost.
    private func place(of pixel: PicturePixel, in picture: SentPicture) -> CGPoint? {
        guard let now = frames.newest(of: picture.display) else { return nil }
        let (x, y) = (Int(pixel.x.rounded(.down)), Int(pixel.y.rounded(.down)))
        let patch = PixelRect(
            x: x - Self.patch.width / 2, y: y - Self.patch.height / 2, width: Self.patch.width, height: Self.patch.height
        )
        let corner = PatchMove(right: picture.part.x, down: picture.part.y)
        guard case let .found(right, down) = PatchSearch(for: patch, of: picture.gray, at: corner)?.place(in: now.gray),
              (right, down) != (0, 0) else { return nil }
        let area = now.display.place(of: PixelRect(x: corner.right + x + right, y: corner.down + y + down, width: 1, height: 1))
        return CGPoint(x: area.midX, y: area.midY)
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
