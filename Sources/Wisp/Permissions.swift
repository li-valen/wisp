import AppKit
import ApplicationServices
import AVFoundation
import Combine
import os
import Speech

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

    var allGranted: Bool { Kind.allCases.allSatisfy(isGranted) }

    private static let watchSeconds = 120
    private static let log = Logger(subsystem: "com.valen.wisp", category: "permissions")

    private let defaults: UserDefaults
    private var watcher: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
        update(\.screen, to: CGPreflightScreenCaptureAccess())
        update(\.microphone, to: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        update(\.speech, to: SFSpeechRecognizer.authorizationStatus() == .authorized)
        update(\.accessibility, to: AXIsProcessTrusted())
    }

    /// Shows the system prompt if macOS will still show one, otherwise opens the matching page in System Settings.
    func request(_ kind: Kind) {
        refresh()
        guard !isGranted(kind) else { return }

        switch kind {
        case .screen: requestScreen()
        case .microphone: requestMicrophone()
        case .speech: requestSpeech()
        case .accessibility: requestAccessibility()
        }
        watch(kind)
    }

    // MARK: - One request per permission

    /// macOS prompts for this once and never says whether it did, so a repeat request also opens System Settings.
    private func requestScreen() {
        let isRepeat = markAsked(.screen)
        _ = CGRequestScreenCaptureAccess()
        if isRepeat { openSettings(for: .screen) }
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

    /// The first request shows the system alert, which has its own button to System Settings. Later ones go straight there.
    private func requestAccessibility() {
        guard !markAsked(.accessibility) else { return openSettings(for: .accessibility) }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // MARK: - Helpers

    private func update(_ path: ReferenceWritableKeyPath<Permissions, Bool>, to value: Bool) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// Remembers that a prompt was shown. Returns whether it had been shown before, in this run or an earlier one.
    private func markAsked(_ kind: Kind) -> Bool {
        let key = "permissionAsked.\(kind)"
        let wasAsked = defaults.bool(forKey: key)
        defaults.set(true, forKey: key)
        return wasAsked
    }

    /// macOS does not announce a switch flipped in System Settings, so look once a second for a short while.
    private func watch(_ kind: Kind) {
        watcher?.cancel()
        watcher = Task { [weak self] in
            for _ in 0..<Self.watchSeconds {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.refresh()
                if self.isGranted(kind) { return }
            }
        }
    }

    private func openSettings(for kind: Kind) {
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
            return
        }
    }
}
