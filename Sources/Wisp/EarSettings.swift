import Combine
import Foundation
import WispCore
import WispEars

/// Which microphone Wisp listens with and for which language, and what there is to choose from.
@MainActor
final class EarSettings: ObservableObject {
    @Published private(set) var choice: EarChoice
    @Published private(set) var microphones: [InputMicrophone] = []
    /// The one that macOS uses.
    @Published private(set) var standard: InputMicrophone?
    @Published private(set) var languages: [OfferedLanguage] = []
    @Published private(set) var way: SpeechWay?
    /// The list of microphones is there.
    @Published private var hasLooked = false
    /// Why the settings did not open.
    @Published private(set) var problem: String?
    /// Called when something else was chosen.
    var onChoice: (() -> Void)?
    /// True for a while after the person went to System Settings. The panel stays open, because it says what to do there.
    private(set) var isWaitingForUser = false

    private let defaults: UserDefaults
    private let parts: EarParts
    private let dictation: Dictation
    private var looking: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    private var arrivals: AnyCancellable?
    private var closing: AnyCancellable?, readiness: AnyCancellable?

    private static let settingsPoll: Duration = .seconds(1)
    private static let mostPolls = 120

    init(defaults: UserDefaults, parts: EarParts, dictation: Dictation) {
        (self.defaults, self.parts, self.dictation) = (defaults, parts, dictation)
        choice = .saved(in: defaults)
        dictation.use(choice)
    }

    // MARK: - Choosing

    /// Nil goes by macOS.
    func listen(with id: String?) {
        let found = id.flatMap { id in microphones.first { $0.id == id } }.map { EarChoice.Microphone(id: $0.id, name: $0.name) }
        guard id == nil || found != nil else { return }  // it was unplugged with the menu open
        take(EarChoice(microphone: found, language: choice.language, hearsWithMac: choice.hearsWithMac))
    }

    /// Nil goes by the languages of the Mac.
    func listen(for language: String?) {
        take(EarChoice(microphone: choice.microphone, language: language, hearsWithMac: choice.hearsWithMac))
    }

    /// With macOS, or with Wisp's own model.
    func hear(withMac isMac: Bool) {
        take(EarChoice(microphone: choice.microphone, language: choice.language, hearsWithMac: isMac))
        model?.getReady()
    }

    /// What Wisp hears with by itself. Nil if only macOS hears, as in tests.
    var model: EarModel? { dictation.model }

    /// Whether that language would be heard on this Mac alone, by whoever listens now.
    func staysHere(_ language: OfferedLanguage) -> Bool {
        language.isOnThisMac || !choice.hearsWithMac && model?.canHear == true && Parakeet.languages.contains(language.id)
    }

    /// The language that counts now, or nil if nobody has looked or macOS knows none of them.
    var listensFor: Locale? {
        switch way {
        case .onThisMac(let language), .throughApple(let language): return language
        case .notAtAll, nil: return nil
        }
    }

    private func take(_ next: EarChoice) {
        guard next != choice else { return }
        choice = next
        next.save(in: defaults)
        dictation.use(next)
        way = dictation.way()
        problem = nil
        onChoice?()
    }

    /// The chosen language with the person's own region, or nil if they go by the Mac.
    var chosenLanguage: Locale? {
        choice.language.map { SpokenLanguage.user(chosen: $0, preferred: Locale.preferredLanguages, current: .current) }
    }

    // MARK: - What there is

    /// The chosen one while it is not connected. Nil as long as nobody has looked.
    var missingMicrophone: EarChoice.Microphone? {
        guard hasLooked, let chosen = choice.microphone, !microphones.contains(where: { $0.id == chosen.id }) else { return nil }
        return chosen
    }

    /// While it is on the screen, microphones come and go in the menu.
    func shown() {
        arrivals = parts.microphones.watch(.main) { [weak self] in MainActor.assumeIsolated { self?.look() } }
        look()
    }

    func hidden() {
        arrivals = nil
        looking?.cancel()
        stopWaiting()
    }

    /// `hidden()` by itself once More is closed. A window that is gone may not tell its views so before it is shown again.
    func follow(_ isShown: some Publisher<Bool, Never>) {
        closing = isShown.removeDuplicates().sink { [weak self] in if !$0 { self?.hidden() } }
    }

    /// The person may come back from System Settings with another language. The lists come from the background, because the first look at
    /// the sound system takes 50 ms and the languages 300.
    func look() {
        lookAtWay()
        looking?.cancel()
        looking = Task { [parts] in
            let (all, standard) = await Self.inBackground { (parts.microphones.all(), parts.microphones.current().flatMap(parts.microphones.id)) }
            guard !Task.isCancelled else { return }
            (microphones, self.standard, hasLooked) = (all, all.first { $0.id == standard }, true)
            let languages = await Self.inBackground(parts.languages)
            if !Task.isCancelled { self.languages = languages }
        }
    }

    /// Waits for the lists.
    func settle() async { await looking?.value }

    private static func inBackground<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await Task.detached(priority: .userInitiated, operation: work).value
    }

    private func lookAtWay() {
        let next = dictation.way()
        if way != next { way = next }
    }

    /// Does at launch what would hold up the first question.
    func getReady() {
        lookAtWay()
        model?.getReady()
        // Once it can hear, a language that went to Apple stays here.
        readiness = model?.$status.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.lookAtWay() }
    }

    // MARK: - System Settings

    /// Shows where languages are added, and watches for a while whether the chosen one was. The panel says so then by itself.
    func openSettings() {
        stopWaiting()
        guard parts.openSettings() else {
            problem = "System Settings did not open. Go to Keyboard there, and then to Dictation."
            return
        }
        isWaitingForUser = true
        waiting = Task { [weak self] in
            for _ in 0 ..< Self.mostPolls {
                do { try await Task.sleep(for: Self.settingsPoll) } catch { return }  // the panel was closed
                guard !Task.isCancelled, let self else { return }
                self.lookAtWay()
                if case .onThisMac = self.way {
                    self.look()
                    break
                }
            }
            self?.isWaitingForUser = false
        }
    }

    private func stopWaiting() {
        waiting?.cancel()
        (waiting, isWaitingForUser) = (nil, false)
        if problem != nil { problem = nil }
    }
}
