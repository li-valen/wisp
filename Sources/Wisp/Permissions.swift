import AppKit
import AVFoundation
import Combine
import os
import Speech

/// How macOS answers without being asked to prompt. Tests put their own answers here.
struct PermissionReader {
    let screen: () -> Bool
    let microphone: () -> Bool
    let speech: () -> Bool
    let accessibility: () -> Bool

    static let system = PermissionReader(
        screen: { CGPreflightScreenCaptureAccess() },
        microphone: { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized },
        speech: { SFSpeechRecognizer.authorizationStatus() == .authorized },
        accessibility: { AccessibilityAccess.isGranted }
    )
}

/// The four macOS permissions Wisp relies on. Reading them never prompts; only `request(_:)` does.
@MainActor
final class Permissions: ObservableObject {
    enum Kind: CaseIterable {
        case screen, microphone, speech, accessibility
    }

    @Published private(set) var screen = false
    @Published private(set) var microphone = false
    @Published private(set) var speech = false
    @Published private(set) var accessibility = false
    /// From macOS 15 on, a second question comes with the first picture an app takes. Setup takes that picture, so the
    /// question does not come up in the middle of the user's first one.
    @Published private(set) var needsFirstPicture = false
    /// Why the last request did not work, in words for the panel.
    @Published private(set) var problem: String?

    /// True for a while after a request, when the user is probably answering macOS or looking at System Settings.
    private(set) var isWaitingForUser = false

    /// Off while the shortcut has an ordinary key, which macOS hands to Wisp without this permission.
    @Published var isAccessibilityNeeded = true
    /// What Wisp asks for, in the order the panel shows it.
    var needed: [Kind] { Kind.allCases.filter { $0 != .accessibility || isAccessibilityNeeded } }
    var allGranted: Bool { needed.allSatisfy(isGranted) }
    /// A task on the Mac came to nothing without Accessibility. With a shortcut that does without it, nobody has asked for it so far.
    @Published var isWantedForSteps = false
    var isMissingForSteps: Bool { isWantedForSteps && !isAccessibilityNeeded && !accessibility }

    private static let watchSeconds = 120
    private static let screenAskedKey = "permissionAsked.screen"
    private static let pictureTakenKey = "hasTakenPicture"
    private static let log = Logger(subsystem: "com.valen.wisp", category: "permissions")

    private let defaults: UserDefaults
    private let reader: PermissionReader
    private var watcher: Task<Void, Never>?
    /// The switch can read as on although the user turned the second question down.
    private var isPictureDeclined = false
    private var hasPromptedForAccessibility = false

    /// macOS was asked for it when Wisp was open before, so an entry from then can be in the list.
    private let wasScreenAskedBefore: Bool

    init(defaults: UserDefaults = .standard, reader: PermissionReader = .system) {
        self.defaults = defaults
        self.reader = reader
        wasScreenAskedBefore = defaults.bool(forKey: Self.screenAskedKey)
        refresh()
    }

    func isGranted(_ kind: Kind) -> Bool {
        switch kind {
        case .screen: return screen
        case .microphone: return microphone
        case .speech: return speech
        case .accessibility: return accessibility
        }
    }

    /// Reads the current state. Safe to call often: nothing is published unless something changed.
    func refresh() {
        refreshScreen()
        update(\.microphone, to: reader.microphone())
        update(\.speech, to: reader.speech())
        update(\.accessibility, to: reader.accessibility())
    }

    private func refreshScreen() {
        let isSwitchedOn = reader.screen()
        if !isSwitchedOn {
            // Turning the switch off, or `tccutil reset`, also withdraws the answer to the second question.
            isPictureDeclined = false
            if defaults.bool(forKey: Self.pictureTakenKey) { defaults.removeObject(forKey: Self.pictureTakenKey) }
        }
        update(\.screen, to: isSwitchedOn && !isPictureDeclined)
        guard #available(macOS 15, *) else { return }
        update(\.needsFirstPicture, to: screen && !defaults.bool(forKey: Self.pictureTakenKey))
    }

    /// Notes whether macOS let Wisp take a picture. Only that shows how the second question was answered.
    func pictureAttempted(isAllowed: Bool) {
        isPictureDeclined = !isAllowed
        if isAllowed { defaults.set(true, forKey: Self.pictureTakenKey) }
        refreshScreen()
    }

    /// Shows the system prompt if macOS will still show one, otherwise opens the matching page in System Settings.
    func request(_ kind: Kind) {
        refresh()
        problem = nil
        guard !isGranted(kind) else { return }

        switch kind {
        case .screen: requestScreen()
        case .microphone: requestMicrophone()
        case .speech: requestSpeech()
        case .accessibility: requestAccessibility()
        }
        watch(kind)
    }

    /// What to know about Screen Recording while it is off. After a new build, macOS can keep an entry of the old one that is on and does
    /// not count.
    var screenHint: String {
        wasScreenAskedBefore || isPictureDeclined
            ? "Already on for Screen Recording? Then remove Wisp there with \u{2212} and add it again with +."
            : "For Screen Recording, macOS may reopen Wisp."
    }

    // MARK: - One request per permission

    /// macOS prompts for this once and never says whether it did, so a repeat request also opens System Settings.
    private func requestScreen() {
        guard !CGPreflightScreenCaptureAccess() else { return takeFirstPicture() }
        let isRepeat = defaults.bool(forKey: Self.screenAskedKey)
        defaults.set(true, forKey: Self.screenAskedKey)
        _ = CGRequestScreenCaptureAccess()
        if isRepeat { openSettings(for: .screen) }
    }

    /// Takes a tiny picture and throws it away, so that macOS asks its second question now.
    func takeFirstPicture() {
        problem = nil
        Task {
            do {
                try await ScreenCapture.rehearse()
                pictureAttempted(isAllowed: true)
            } catch ScreenCaptureError.permissionNeeded {
                pictureAttempted(isAllowed: false)
                openSettings(for: .screen)
            } catch {
                Self.log.error("The first picture failed: \(error.localizedDescription, privacy: .public)")
                problem = error.localizedDescription
            }
        }
    }

    private func requestMicrophone() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
            return openSettings(for: .microphone)
        }
        AVCaptureDevice.requestAccess(for: .audio) { @Sendable [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func requestSpeech() {
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else {
            return openSettings(for: .speech)
        }
        SFSpeechRecognizer.requestAuthorization { @Sendable [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// The system alert puts Wisp on the list and has its own button to System Settings. After that, once per launch, go
    /// straight there. This is not remembered for longer, because `tccutil reset` takes Wisp off the list again.
    private func requestAccessibility() {
        guard !hasPromptedForAccessibility else { return openSettings(for: .accessibility) }
        hasPromptedForAccessibility = true
        AccessibilityAccess.prompt()
    }

    // MARK: - Helpers

    private func update(_ path: ReferenceWritableKeyPath<Permissions, Bool>, to value: Bool) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// macOS does not announce a switch flipped in System Settings, so look once a second for a short while.
    private func watch(_ kind: Kind) {
        watcher?.cancel()
        isWaitingForUser = true
        watcher = Task { [weak self] in
            for _ in 0..<Self.watchSeconds {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }  // a newer request took over
                guard !Task.isCancelled, let self else { return }
                self.refresh()
                if self.isGranted(kind) { break }
            }
            self?.isWaitingForUser = false
        }
    }

    func openSettings(for kind: Kind) {
        let page: String
        switch kind {
        case .screen: page = "Privacy_ScreenCapture"
        case .microphone: page = "Privacy_Microphone"
        case .speech: page = "Privacy_SpeechRecognition"
        case .accessibility: page = "Privacy_Accessibility"
        }
        let address = "x-apple.systempreferences:com.apple.preference.security?\(page)"
        guard let url = URL(string: address), NSWorkspace.shared.open(url) else {
            Self.log.error("Could not open System Settings at \(page, privacy: .public)")
            problem = "System Settings did not open. Open it yourself, under Privacy & Security."
            return
        }
    }
}
