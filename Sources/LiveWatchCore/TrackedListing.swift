import CoreGraphics
import WispHandsCore

/// HANDS.md's element list, for a screen that moves while Claude writes.
///
/// A pixel belongs to the picture Claude has. It is moved along with what it shows there, or left alone if that cannot be
/// found: a canvas or a game looks different and still has to be clicked. It is refused in two cases: the whole display is gone
/// or lies elsewhere now, or it was on a control of the list and another one is in its place, such as a button of a dialog that
/// has come up. That goes for both ends of a drag. An element goes by its number, which the listing looks up itself. Here it is
/// only refused if the app has given the number to another thing with the same name since.
///
/// While there is no live view, all of this is left to the listing underneath: nothing is refused, and nothing is read twice. So it is while
/// something else is in front of the window that the task works in: the pictures of the display show that. Only another control in the place of the
/// one that Claude saw is still refused.
public struct TrackedListing: ElementListing {
    /// How much around a pixel has to look the same, in pixels of the picture. About a short word or a small button.
    private static let patch = (width: 48, height: 24)

    let listing: any ElementListing
    let told = ToldElements()
    private let sent: any SentPictures
    private let frames: any LiveFrames
    private let present: PresentFrames

    public init(
        listing: any ElementListing, sent: any SentPictures, frames: any LiveFrames, clock: any WatchClock = SystemWatchClock()
    ) {
        self.listing = listing
        self.sent = sent
        self.frames = frames
        present = PresentFrames(frames, clock: clock)
    }

    public func begin() async {
        await told.forget()
        await listing.begin()
    }

    /// The task is over. Neither lists nor pictures are kept.
    public func forget() async { await told.forget() }

    public func number(of name: String, for command: HandCommand) async throws -> ElementID { try await listing.number(of: name, for: command) }
    public func inFront() async -> FrontApp? { await listing.inFront() }
    public func workplace() async -> FrontApp? { await listing.workplace() }
    public func work(in app: FrontApp?) async { await listing.work(in: app) }
    public func sight() async -> Sight { await listing.sight() }
    public func lastSight() async -> Sight { await listing.lastSight() }
    public func isUsed() async -> Bool { await listing.isUsed() }
    public func canBeSeen() async -> Bool { await listing.canBeSeen() }
    public func hasVisited(since moment: ContinuousClock.Instant) async -> Bool { await listing.hasVisited(since: moment) }
    public func hasTyped(since moment: ContinuousClock.Instant) async -> Bool { await listing.hasTyped(since: moment) }
    public func namedWindow() async -> Int? { await listing.namedWindow() }
    public func staysInTab() async -> Bool { await listing.staysInTab() }
    public func judges(_ asksBeforeRisky: Bool) async { await listing.judges(asksBeforeRisky) }
    public func taskBegins() async { await listing.taskBegins() }

    public func read() async throws -> ElementList {
        let list = try await looking { try await listing.read() }
        await told.note(list)
        return list
    }

    /// Reads a list, and keeps how the screen looked for when Claude gets it. `isNew`: for a task that has yet to begin.
    func looking(isNew: Bool = false, _ read: () async throws -> ElementList) async throws -> ElementList {
        let begin = present.now
        let before = present.glances(since: begin)
        let list = try await read()
        let isSeen = (list.app?.sight ?? .inFront) == .inFront
        let looks = (isSeen ? present.glances(since: begin) : []).compactMap { after in
            before.first { $0.display.id == after.display.id }.flatMap { ScreenGlance(from: $0, to: after) }
        }
        await told.keep(list, looks: looks, isNew: isNew)
        return list
    }

    /// The list as it is now, which Claude does not get.
    private func secondLook() async throws -> ToldElements.SecondLook {
        guard let listing = listing as? any ElementPeeking else {
            return ToldElements.SecondLook(list: try await listing.read(), isLearnt: true)
        }
        return ToldElements.SecondLook(list: try await listing.peek(), isLearnt: false)
    }

    /// The live view has begun, and the screens look like this now. See `ToldElements.saw`.
    func saw(_ looks: [ScreenGlance]) async { await told.saw(looks) }

    public func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        guard await sent.isOpen else { return try await listing.aim(command, on: screens) }
        guard await listing.lastSight() == .inFront else { return try await aimBehind(command, on: screens) }
        let targets = command.targets
        var followed: [Followed] = []
        for target in targets {
            if case let .element(id) = target, await told.wasRenamed(id) { throw HandsFailure.gone }
            followed.append(try await follow(target, on: screens))
        }
        let aim = try await listing.aim(command.aimed(at: followed.map(\.target)), on: screens)
        // A scroll is for what lies around the place, and the one before it may well have brought another row there.
        if case .scroll = command { return aim }
        for (index, one) in followed.enumerated() {
            guard let place = one.doubt, await told.control(at: place) != nil else { continue }
            // What is under the other end of a drag, the listing does not say. Nothing is asked for a scroll besides that.
            let there = index == 0 ? aim : try await listing.aim(.scroll(.down, at: one.target), on: screens)
            if await told.isReplaced(at: place, by: there.context) { throw HandsFailure.gone }
        }
        for (target, point) in zip(targets, [aim.point, aim.end]) {
            guard case let .element(id) = target, let point else { continue }
            let isSame = try await told.stillMeans(id, at: point, now: present) { try await secondLook() }
            guard isSame else { throw HandsFailure.gone }
        }
        return aim
    }

    private func aimBehind(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        let aim = try await listing.aim(command, on: screens)
        if case .scroll = command { return aim }
        for (index, target) in command.targets.enumerated() {
            if case let .element(id) = target, await told.wasRenamed(id) { throw HandsFailure.gone }
            guard case let .pixel(pixel) = target, let place = screens.lazy.compactMap({ $0.point(of: pixel) }).first,
                  await told.control(at: place) != nil else { continue }
            let there = index == 0 ? aim : try await listing.aim(.scroll(.down, at: target), on: screens)
            if await told.isReplaced(at: place, by: there.context) { throw HandsFailure.gone }
        }
        return aim
    }

    // MARK: - Pixels

    private struct Followed {
        let target: HandTarget
        /// Where on the desktop Claude saw it, if no picture shows for sure that this is what the target means now.
        var doubt: CGPoint?
    }

    private func follow(_ target: HandTarget, on screens: [ScreenFrame]) async throws -> Followed {
        guard case let .pixel(pixel) = target, let picture = await sent.picture(number: pixel.screen),
              let named = picture.screen.point(of: pixel) else { return Followed(target: target) }
        // Unplugged, or the displays were arranged anew: macOS would click whatever lies at the nearest edge. While the feed is
        // off, nothing is known about that.
        let displays = frames.displays
        guard displays.isEmpty || displays.contains(where: picture.isStillInPlace) else { throw HandsFailure.gone }
        let patch = patch(around: pixel, of: await told.control(at: named), in: picture)
        let place = try await place(of: patch, in: picture)
        let now = place.flatMap { point(of: pixel, in: picture, moved: $0.move) } ?? named
        let doubt = place?.isSure == true ? nil : named
        // Only the listing's own screens mean something to it, and a part of a screen is none of them.
        if now == named, screens.contains(picture.screen) { return Followed(target: target, doubt: doubt) }
        // If it is on none of them, its number means another display to the listing.
        guard let new = screens.lazy.compactMap({ $0.pixel(of: now) }).first else { throw HandsFailure.gone }
        return Followed(target: .pixel(new), doubt: doubt)
    }

    /// What to look for, in pixels of the picture. `control` is what the list says is there, and is looked for as a whole,
    /// because its middle is often plain. Not a very large one, such as a wide row with a picture: something in it may well have
    /// changed.
    private func patch(around pixel: PicturePixel, of control: ScreenElement?, in picture: SentPicture) -> PixelRect {
        let (x, y) = (Int(pixel.x.rounded(.down)), Int(pixel.y.rounded(.down)))
        let usual = PixelRect(
            x: x - Self.patch.width / 2, y: y - Self.patch.height / 2, width: Self.patch.width, height: Self.patch.height
        )
        guard let control, let display = frames.displays.first(where: { $0.id == picture.display }),
              let place = display.pixels(of: control.frame), place.width <= WatchLimits.control.width,
              place.height <= WatchLimits.control.height, place.area > usual.area else { return usual }
        return PixelRect(x: place.x - picture.part.x, y: place.y - picture.part.y, width: place.width, height: place.height)
    }

    /// What has become of that patch. Nil when nobody knows.
    private func place(of patch: PixelRect, in picture: SentPicture) async throws -> PatchPlace? {
        guard let display = frames.displays.first(where: { $0.id == picture.display }),
              let now = try await present.frame(of: display) else { return nil }
        let corner = PatchMove(right: picture.part.x, down: picture.part.y)
        return PatchSearch(for: patch, of: picture.gray, at: corner)?.find(in: now.gray)
    }

    /// Where on the desktop the pixel is now. Nil if it has not moved.
    private func point(of pixel: PicturePixel, in picture: SentPicture, moved move: PatchMove) -> CGPoint? {
        guard move != .still, let display = frames.displays.first(where: { $0.id == picture.display }) else { return nil }
        let (x, y) = (Int(pixel.x.rounded(.down)) + picture.part.x, Int(pixel.y.rounded(.down)) + picture.part.y)
        let area = display.place(of: PixelRect(x: x + move.right, y: y + move.down, width: 1, height: 1))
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
