import AppKit
import LiveWatchCore
import WispCore
import WispHands
import WispHandsCore

/// Wisp's hands: `HandsLoop` with the real Mac or a stand-in, connected to the app. Every question goes through it, also one with
/// nothing to do. HANDS.md says how it works.
@MainActor
final class Hands {
    private let makeTools: @MainActor () throws -> HandsTools
    private let link: HandsLink
    /// Watches the screens while a task acts. Nil if there is nothing to watch them with, as in most tests.
    private var watch: TaskWatch?
    private let makeFeed: (() -> any LiveFeed)?
    private let pages: any PageReading
    /// Made at launch, because the keyboard layout is read then. If macOS refuses that, questions are answered all the same, and the
    /// first step says why it cannot be done.
    private lazy var loop = makeLoop()
    private var hasTools = false
    private var plain: HandsTools?
    /// Those of the loop, for steps that Wisp knows by itself: nobody notes them as a part of a task.
    var plainTools: HandsTools {
        _ = loop
        return plain ?? .refusing(HandsFailure.system("there are no hands"))
    }
    /// For what they have done in the middle of a task: hands of their own, which know nothing of its window and what it watches for. Made when they are
    /// needed first.
    private(set) lazy var besideTools = makeBesideTools()
    private var hasBesideTools = false
    /// Whether the person talks to Wisp, or has something done beside a task. Meanwhile the hands of the task rest.
    var isResting: Bool {
        get { rest.isOn }
        set { rest.isOn = newValue }
    }
    private let rest = HandsRest()
    private var clickedWisp: @Sendable () -> Void = {}, stays: @Sendable () -> Void = {}
    /// What was done for the last answer, and how it ended.
    var log: TaskLog { link.log }
    /// Whether macOS gave Wisp what it needs to click and type. The permission is another matter.
    var canWork: Bool {
        _ = loop
        return hasTools
    }

    init(_ makeTools: @escaping @MainActor () throws -> HandsTools, camera: Camera, pages: any PageReading = NoPages()) {
        (self.makeTools, makeFeed, self.pages) = (makeTools, camera.feed, pages)
        link = HandsLink(camera: TaskCamera(camera: camera))
    }

    /// Whether a step was really carried out is noted here, and not believed from what Claude says.
    private func tools() -> HandsTools {
        do {
            let made = try guardedTools().with(rest: rest)
            // What they type has to be known again all the same: a later answer may repeat it.
            (hasTools, plain) = (true, made.noting { [link] in link.state?.diary.note($0) })
            (clickedWisp, stays) = (made.clickedWisp, made.letsStay)
            return made.noting { [link] in link.note($0) }
        } catch { return .refusing(error) }
    }

    private func guardedTools() throws -> HandsTools {
        try makeTools().guarded { [link] in await link.state?.door.refusal(of: $0, at: $1, reaching: $2) }
    }

    private func makeBesideTools() -> HandsTools {
        hasBesideTools = true
        do { return try guardedTools().noting { [link] in link.state?.diary.note($0) } } catch { return .refusing(error) }
    }

    private func makeLoop() -> HandsLoop {
        let (tools, camera) = (tools(), link.camera)
        guard let makeFeed else { return HandsLoop(brain: link, pictures: camera, stage: link, tools: tools, settings: HandsSettings()) }
        let watch = TaskWatch(feed: makeFeed(), tools: tools, camera: camera)
        watch.onEnd = { [weak self] in self?.loop.stop(.app) }
        self.watch = watch
        // All three or none. With `link` itself nobody would know which pictures Claude has.
        let parts = watch.eyes.parts
        return HandsLoop(brain: parts.brain(link), pictures: watch.eyes, stage: link, tools: parts.tools, settings: HandsSettings())
    }

    func connect(to state: AppState) {
        link.state = state
        state.drawings.parts = { [weak self] in self?.watch?.eyes.parts.origins ?? [:] }
        state.drawings.keeper.fit = { [weak self] in self?.fit ?? .nothing }
        state.drawings.keeper.desk = state.camera.windows
        loop.pages = pages
        loop.openConnection = { [weak state] in state?.openConnection() }
    }

    /// From now on a click on one of Wisp's own boards is no use of the window that a task works in. Once, when Wisp starts.
    func watchOwnClicks() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            self?.clickedWisp()
            return event
        }
    }

    /// They have said "stop", and an app that is still starting shall not come forward any more.
    func dropStarting() {
        plainTools.dropsStarting()
        if hasBesideTools { besideTools.dropsStarting() }
    }

    /// Returns once no step of a task is under way that something else could come between.
    func isAtRest() async {
        do { try await rest.isAtRest() } catch { return }  // whoever waits was stopped
    }

    /// Something was done for them beside a task.
    func didForThem(_ deed: Person.Deed) { plainTools.didForThem(deed) }

    /// Something that the person has just named comes to the front in another way than with a step.
    func letsStay() {
        stays()
        if hasBesideTools { besideTools.letsStay() }
    }

    /// Call it when the person begins to ask: Chrome and some other apps need a moment before their window can be read.
    func getReady() { loop.getReady() }

    /// Call it when the pictures are taken. The list of what can be used is then of the same moment, and no question waits for it.
    @discardableResult
    func lookAhead() -> EarlyList { loop.lookAhead() }

    /// The same for a question that may never be asked. Nothing changes for an answer that is still going on. `use` makes it count.
    func peek() -> EarlyList { loop.peek() }
    func use(_ list: EarlyList) { loop.use(list) }

    /// The page of the app in front now, for a question that may be about it. Nothing is read until somebody asks for it.
    /// - Parameter list: The list of the same moment, which says what the window is called.
    func pageAhead(seenIn list: EarlyList) -> PageAhead {
        let patience: Duration = .milliseconds(400)
        return pageAhead { await list.app(within: patience) }
    }

    /// The same before another app comes to the front. Returns once it is known which window it is.
    func pageInFront() async -> PageAhead {
        let app = await loop.inFront()
        return pageAhead { app }
    }

    private func pageAhead(seenAs app: @escaping @MainActor () async -> WispHandsCore.FrontApp?) -> PageAhead {
        PageAhead(pages, of: FrontApp.process().map(PageOwner.process) ?? .front, seenAs: app)
    }

    /// A question goes to Claude, or all of its answer was heard.
    func answerBegins() {
        log.begin()
        pages.answerBegins()
    }
    func answerWasHeard() { pages.answerWasHeard() }

    /// What `run` would ask first, if it were called now.
    static func firstTurn(_ request: String, on screens: [CapturedScreen], list: EarlyList?) -> HandsTurn {
        HandsLoop.firstTurn(request, pictures: TaskCamera.pictures(of: screens), list: list)
    }

    static func frames(of screens: [CapturedScreen]) -> [ScreenFrame] {
        screens.enumerated().map { TaskCamera.frame(of: $1, number: $0 + 1) }
    }

    /// Call it with the pictures as soon as they are there. The list is then ready to be sent when the words are.
    func pictured(_ screens: [CapturedScreen]) {
        loop.expect(Self.frames(of: screens))
    }

    /// Asks Claude, and does what the answer does.
    /// - Parameters:
    ///   - canAct: Whether steps count. Without it the answer only talks and draws.
    ///   - looksAhead: Whether the next look of a task is taken while the screen still settles after the last step.
    ///   - remembersTurns: Whether the connection still has the pictures of the turns before.
    ///   - page: What the question has to do with web pages.
    func run(
        _ request: String, on screens: [CapturedScreen], asksBeforeRisky: Bool, canAct: Bool, looksAhead: Bool = false,
        remembersTurns: Bool = false, isTeaching: Bool = false, page: PageStart = PageStart()
    ) async throws -> HandsOutcome {
        loop.settings = HandsSettings(askBeforeRisky: asksBeforeRisky)
        (loop.settings.looksAhead, loop.settings.catchesExcuses) = (looksAhead, !isTeaching)
        // The words of a guest are not the person's: whatever changes the Mac itself is asked about, also if that is all they are about.
        if let state = link.state, state.door.guest == nil {
            let last = state.conversation.exchanges.last
            loop.settings.asked = AskedChanges(in: page.words, after: last, onBoards: state.drawings.commands)
            loop.settings.showing = SeeingWords.showing(for: page.words, after: last)
            loop.settings.mayCopy = CopyingWords.askForIt(page.words, after: last)
            loop.settings.mayLose = LosingWords.askForIt(page.words, after: last)
        } else {
            loop.settings.showing = .never
            (loop.settings.mayCopy, loop.settings.mayLose) = (CopyingWords.askForIt(page.words), LosingWords.askForIt(page.words))
        }
        defer { loop.settings.asked = .nothing }  // nobody's words are kept for longer than their task
        await link.state?.door.hands.isOver()  // both use the same watcher, and borrow the same front
        let answer = watch?.begin(remembersTurns: remembersTurns)
        // However it ends. What was known of the screens goes with it, and nothing is watched while the voice still talks.
        defer { if let answer { watch?.eyes.end(answer) } }
        return try await loop.run(request, pictures: link.camera.begin(with: screens), canAct: canAct, page: page)
    }

    /// Call it before the first step of an answer: something begins to change on the screens, and there may be a next picture. From here on
    /// the screens are watched as long as that is wanted. Nothing waits for it.
    func expectPicture(watching isWanted: @escaping @MainActor () -> Bool = { false }) {
        link.camera.getReady()
        watch?.start(asLongAs: isWanted)
    }

    /// Whether what this opens lies behind the window that they look at. A page or a folder can go into that very window.
    func opensBehind(_ command: HandCommand) -> Bool {
        let isForGuest = link.state?.door.guest != nil
        return command.opensApp && (isForGuest || loop.settings.showing == .atTheEnd)
    }

    /// Returns once a task that may just be ending has let go of everything.
    func isOver() async { await loop.isOver() }

    /// The task is over, although it may still have to let go of a key.
    func stopWatching() { watch?.stop() }

    /// The screens that a turn is about, with the pictures that came with it.
    func screens(of look: ScreenLook) -> [CapturedScreen] { link.camera.screens(with: look.pictures) }

    /// Whether the window in front is still called what it was at the look before.
    var isOnSamePage: Bool { link.isOnSamePage }

    /// The smallest control at a place on the desktop, in the list that Claude got last. Both in AppKit global coordinates.
    func control(at place: CGPoint) -> CGRect? {
        let height = TaskCamera.mainHeight
        let spot = QuartzSpace.flipped(place, mainHeight: height)
        let smallest = link.controls.filter { $0.contains(spot) }.min { $0.area < $1.area }
        return smallest.map { QuartzSpace.flipped($0, mainHeight: height) }
    }

    /// What a mark can sit on: the controls of that list, in AppKit global coordinates. Nothing for an answer that got none.
    var fit: MarkFit {
        let height = TaskCamera.mainHeight
        func onDesktop(_ rect: CGRect) -> CGRect { QuartzSpace.flipped(rect, mainHeight: height) }
        return MarkFit(controls: link.controls.map(onDesktop), fixed: link.fixed.map(onDesktop), window: link.window.map(onDesktop))
    }
}

/// Claude on one side, the voice, the companion and the question to the user on the other. The loop holds on to it, so it must not hold
/// on to the app.
@MainActor
final class HandsLink: HandsBrain, HandsStage {
    let camera: TaskCamera
    /// Of whoever is answered.
    var log: TaskLog { state?.door.guest?.log ?? ownLog }
    private let ownLog = TaskLog()
    weak var state: AppState?
    /// Where the controls of the newest list are, and nothing else of it.
    private(set) var controls: [CGRect] = []
    /// Those that do not scroll, and the window they are in.
    private(set) var fixed: [CGRect] = []
    private(set) var window: CGRect?
    /// The app and window that were in front at the last look, and whether it was the same page as at the one before.
    private var page: WispHandsCore.FrontApp?
    private(set) var isOnSamePage = false
    /// The step that the companion has heard of last.
    private var approached: HandCommand?

    init(camera: TaskCamera) { self.camera = camera }

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        guard let state else { throw CancellationError() }
        let list = turn.look.list
        (controls, fixed, window) = (list.elements.map(\.frame), list.elements.filter(\.isFixed).map(\.frame), list.app?.frame)
        notePage(list.app)
        return try await state.reply(to: turn)
    }

    private func notePage(_ app: WispHandsCore.FrontApp?) {
        let next = app.flatMap { $0.sight == .inFront && $0.windowNumber != nil ? $0 : nil }
        isOnSamePage = if let page, let next { page.windowNumber == next.windowNumber && MarkFooting.showsSame(page.window, next.window) } else { false }
        page = next
    }

    var isHoldingBack: Bool { state?.answering?.isHoldingBack ?? false }
    func hear(_ text: String) {
        // The success of something that was handed over, although nothing of it was carried out.
        guard let state, !state.drawings.handover.isOnlyClaim else { return }
        state.play(text)
    }
    func replyEnded() {
        state?.replyEnded()
        state?.drawings.handover.replyEnded()
    }
    func note(_ news: HandsNews) {
        log.note(news)
        state?.diary.note(news)
        // A Return at the end of a text is a step of its own, and nobody flies to that.
        if case let .began(command, aim) = news, command != approached, case .type(_, nil) = command { state?.screenChanges(with: command, at: nil, aim.context) }
        if case let .ended(hasWorked) = news { state?.drawings.handover.tried(hasWorked: hasWorked) }
    }
    func stepFailed(_ failure: HandsFailure) { log.failed(failure) }
    func willAct() async {
        await state?.door.hasLooked()  // from here on the reader is about the window of this task
        await state?.willAct()
    }
    func approach(_ aim: Aim, for command: HandCommand) async {
        approached = command
        await state?.approach(aim, for: command)
    }
    func confirm(_ question: RiskQuestion) async -> Bool { await confirm(question) {} }
    func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void) async -> Bool {
        await state?.confirm(question, show: show) ?? false
    }
    func lends(_ isLending: Bool, for aim: Aim) async { await state?.lends(isLending, for: aim) }
    func waits(for wait: HandsWait?) { state?.waits(for: wait) }
    func isOutOfSight(_ app: String, _ sight: Sight) { state?.isOutOfSight(app, sight) }
    func wentBack(_ app: Int32) { state?.wentBack(app) }
    func hasReplacedClipboard() { state?.hasReplacedClipboard() }
}

// MARK: - Pictures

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
