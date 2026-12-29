import Foundation
import HeadStartCore
import os
import WispCore
import WispHandsCore

/// What Wisp does for `HeadStart` while the person is still talking. What a look is stands in EarlyLook.swift, and how a question is put
/// together without asking it in AppState+HeadStart.swift.
@MainActor
final class EarlyWork: HeadStartWork {
    typealias Request = ScreenQuestion

    /// How long to wait for the list of controls. An early question has the time, and without the list it would never be the same as the
    /// real one. Once the words are there, a moment is still less than asking again takes.
    private enum ListWait {
        static let early: Duration = .milliseconds(400)
        static let atTheEnd: Duration = .milliseconds(150)
    }

    /// Has the conversation, the boards and the hands. It owns this, so it is not held on to.
    weak var state: AppState?
    /// Nil if nothing is to be done early.
    let mac: EarlyMac?
    let camera: Camera
    let connector: Connector
    /// Where the displays are, looked up when the keys went down.
    private(set) var displays: Task<[Shot], Error>?
    /// What an app that came forward early may have covered. Only kept until the question goes out.
    private(set) var covered: CoveredScreen?
    /// From the press until the final words are there. After that nothing more is taken for this question.
    private var isOpen = false
    /// Counts the holds. The keys may be down again while the words of the last one are still being recognized, and what that one ends must
    /// not be the new one's.
    private var hold = 0
    private var releasedHold = 0
    /// A click on the microphone began it. Then no key belongs to another app's shortcut.
    private var isByClick = false
    /// Clicks on the microphone since then. macOS counts them like any other, and they change nothing on the screen.
    private var ownClicks: UInt32 = 0

    init(mac: EarlyMac?, camera: Camera, connector: Connector) {
        self.mac = mac
        self.camera = camera
        self.connector = connector
    }

    func begin(found displays: Task<[Shot], Error>?, isByClick: Bool = false) {
        (self.displays, covered, isOpen) = (displays, nil, true)
        (self.isByClick, ownClicks) = (isByClick, 0)
        hold += 1
    }
    func noteOwnClick() { ownClicks += 1 }
    func end() { (displays, covered, isOpen) = (nil, nil, false) }

    /// The keys went up.
    func released() { releasedHold = hold }
    /// The words of the hold that was let go of are there.
    func endReleased() { if releasedHold == hold { end() } }

    /// With both connections, once the person has chosen one: an early question must not settle that. Before the first picture ever macOS
    /// asks something, and that does not belong into the middle of a sentence.
    var canGuess: Bool {
        guard mac != nil, let state, state.permissions.screen, !state.permissions.needsFirstPicture else { return false }
        return connector.takesEarlyQuestions
    }

    var tellsSettled: Bool { state?.dictation.tellsSettled ?? false }

    /// Does at launch what would take a moment the first time.
    func getReady() async {
        _ = mac?.mark()
        await mac?.findApps()
    }

    /// None if Wisp may not use other apps. What was installed since is there the next time.
    var apps: [AppName] {
        guard let mac, state?.permissions.accessibility == true else { return [] }
        Task { await mac.findApps() }
        return mac.apps() + Self.pages
    }

    /// Those of `KnownSites` that people go to for what is there. A search or a way on a map has an address of its own, and Claude opens that.
    private static let pages = KnownSites.all.filter { !forSearching.contains($0.name) }.map { AppName(name: $0.name, address: $0.address) }
    private static let forSearching: Set = ["Google", "Google Maps", "Google Translate", "Google Scholar", "Wikipedia", "Wolfram Alpha"]

    var keyPresses: UInt32 { isByClick ? 0 : state.flatMap { state in mac?.keyPresses(state.shortcuts.shortcut) } ?? 0 }

    func mark() -> ScreenMark {
        let mark = mac?.mark() ?? ScreenMark(front: "", displays: [], pointer: .zero, inputs: 0)
        return mark.with(isCircled: state?.trail.isMarking ?? false, ownClicks: ownClicks)
    }

    func leave(for words: String) -> EarlyLeave { state?.earlyLeave(for: words) ?? .none }

    func openConnection() {
        if let state { connector.warm(model: state.model, system: state.system) }
    }

    /// The person may go on with something that is on the screen now, and that the app is about to cover.
    func bringForward(_ app: AppName) async throws {
        guard let mac else { return }
        let front = mac.mark().front
        let address = app.address.flatMap(URL.init(string:))
        async let page = isOpen ? state?.hands.pageInFront() : nil
        // Without a picture the app still comes. What went wrong comes up again with the pictures of the question, which reports it.
        let before = isOpen ? try? await camera.capture(found: displays, isPointing: state?.drawings.isPointerOnPanel == false) : nil
        let covers = await page
        try Task.checkCancellation()
        state?.hands.letsStay()  // a task may have opened it behind a moment ago
        if let address { try await state?.hands.open(early: address) } else { try await mac.bringForward(app) }
        guard isOpen, address != nil || mac.mark().front != front, let screen = before?.first else { return }
        covered = CoveredScreen(screen, with: covers, behind: app.name)
    }

    // MARK: - Asking

    func request(for words: String, with look: Look, asOf now: Look) async throws -> ScreenQuestion {
        guard let state else { throw CancellationError() }
        await now.list.isRead(within: now.list === look.list ? ListWait.early : ListWait.atTheEnd)
        try Task.checkCancellation()
        return try await state.wouldAsk(words, on: look.screens, page: look.page, asOf: now)
    }

    func willAsk(_ words: String) { state?.openReady(for: words) }

    func ask(_ request: ScreenQuestion, hear: @escaping @MainActor (ReplyNews) -> Void) async throws {
        for try await piece in try await connector.askEarly(request) { hear(.text(piece)) }
        // A cancelled stream ends quietly, so a cut-off reply would look complete without this check.
        try Task.checkCancellation()
    }

    /// The person mostly goes on talking, so the next one finds everything ready.
    func takeBack(_ request: ScreenQuestion) {
        connector.dropEarly()
        if state?.isHeld == true { connector.warmEarly(model: request.model, system: request.system) }
    }

    func meaning(of error: any Error) -> AskFailure {
        switch (connector.failure(from: error) as? ClaudeError)?.alike {
        // As much as one answer may have is an answer, too.
        case .refused, .cutOff: .answer
        case .rateLimited, .overloaded, .lowCredit, .badKey, .plan(.usageLimit), .plan(.signedOut), .plan(.billsAPIKey), .plan(.missingCLI): .turnedAway
        case .missingKey, .emptyReply, .http, .stream, .plan, .other, nil: .connection
        }
    }

    /// Pictures by size, texts by length.
    func estimatedTokens(for request: ScreenQuestion) -> Int {
        let pictures = request.images.map { TokenEstimate.picture(width: $0.size.width, height: $0.size.height) }
        let texts = [request.system, request.prompt] + request.history.flatMap { [$0.user, $0.assistant] }
        return (pictures + texts.map(TokenEstimate.text)).reduce(0, +)
    }
}

extension Hands {
    /// A page that the person has just named comes up while they go on talking.
    func open(early page: URL) async throws { try await plainTools.opensEarly(page) }
}

extension HeadStart where Work == EarlyWork {
    private static var log: Logger { Logger(subsystem: "com.valen.wisp", category: "head start") }

    /// Reads the counters, and saves them from then on. They are numbers only.
    convenience init(work: EarlyWork, defaults: UserDefaults) {
        let language = SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current).language.languageCode
        var record = GuessRecord()
        do { record = try GuessRecord.saved(in: defaults) } catch { Self.log.error("The counters start again at zero.") }
        self.init(work: work, settings: HeadStartSettings(language: language?.identifier ?? "en"), record: record)
        onRecord = { record in
            do { try record.save(in: defaults) } catch { Self.log.error("The counters could not be saved.") }
        }
        // Only what failed. The error's text could repeat something from the screen.
        onTrouble = { trouble in
            switch trouble {
            case .look: Self.log.notice("An early picture failed.")
            case .guess: Self.log.notice("An early question failed.")
            case .app: Self.log.notice("An app did not open early.")
            }
        }
    }
}

/// An answer that Claude began before the keys went up. Nobody has read any of it.
@MainActor
final class EarlyReply {
    private var answer: EarlyAnswer<EarlyWork>?
    private let connector: Connector

    init(_ answer: EarlyAnswer<EarlyWork>, connector: Connector) {
        self.answer = answer
        self.connector = connector
    }

    /// All that was written until now, and the rest as it comes, if this is just what Claude was asked. If anything is different, the
    /// answer is thrown away. Only the first call gets it.
    func take(for question: ScreenQuestion) -> AsyncThrowingStream<String, Error>? {
        guard let answer, answer.request == question else {
            leave()
            return nil
        }
        self.answer = nil  // whoever reads it is the only one who holds on to it, so it ends with them
        question.meter.reads(from: answer.request.meter)
        connector.keepEarly()
        return answer.pieces
    }

    /// Nobody wants it, unless it was taken already.
    func leave() {
        guard let answer else { return }
        self.answer = nil
        answer.stop()
        connector.dropEarly()
    }
}
