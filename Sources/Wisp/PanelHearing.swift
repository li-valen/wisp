import SwiftUI
import WispCore

/// Which microphone Wisp listens with, which language it listens for, and where the sound goes.
struct HearingSection: View {
    @ObservedObject var ears: EarSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Microphone").accessibilityHidden(true)
                    InkMenu(title: "Microphone", value: ears.choice.microphone?.name ?? HearingWords.automatic) { MicrophoneItems(ears: ears) }
                }
                if let missing = HearingWords.missing(ears) { Text(missing).panelCaption() }
                GridRow {
                    Text("Language").accessibilityHidden(true)
                    InkMenu(title: "Language", value: ears.choice.language.map(ListeningLanguage.name(ofID:)) ?? HearingWords.automatic) {
                        LanguageItems(ears: ears)
                    }
                }
            }
            SpeechWayNote(ears: ears)
        }
        .onAppear(perform: ears.shown)
        .onDisappear(perform: ears.hidden)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in ears.look() }
    }
}

/// What is in the menu for the microphone.
struct MicrophoneItems: View {
    @ObservedObject var ears: EarSettings

    var body: some View {
        line(HearingWords.automaticMicrophone(ears.standard), nil)
        if !ears.microphones.isEmpty || ears.missingMicrophone != nil { Divider() }
        ForEach(ears.microphones) { line(HearingWords.item($0), $0.id) }
        if let missing = ears.missingMicrophone { line("\(missing.name), not connected", missing.id) }
    }

    private func line(_ title: String, _ id: String?) -> some View {
        MenuLine(title: title, isChosen: ears.choice.microphone?.id == id) { ears.listen(with: id) }
    }
}

/// What is in the menu for the language, with those first that the Mac understands by itself.
struct LanguageItems: View {
    @ObservedObject var ears: EarSettings

    var body: some View {
        line(HearingWords.automaticLanguage(ears), nil)
        if !here.isEmpty { Divider() }
        ForEach(here) { line($0.name, $0.id) }
        if !elsewhere.isEmpty { Section("Goes to Apple") { ForEach(elsewhere) { line($0.name, $0.id) } } }
    }

    private var here: [OfferedLanguage] { ears.languages.filter(\.isOnThisMac) }
    private var elsewhere: [OfferedLanguage] { ears.languages.filter { !$0.isOnThisMac } }

    private func line(_ title: String, _ id: String?) -> some View {
        MenuLine(title: title, isChosen: ears.choice.language == id) { ears.listen(for: id) }
    }
}

/// With a tick if it is the chosen one. Pickers would put lines around each group of their own.
private struct MenuLine: View {
    let title: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View { Toggle(title, isOn: Binding { isChosen } set: { _ in choose() }) }
}

/// A system menu behind an inked box.
private struct InkMenu<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: {
            HStack(spacing: 6) {
                Text(value).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                InkGlyphView(glyph: .updown, side: 15)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(InkMenuStyle(seed: title))
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// Where the sound goes, and how to keep it on this Mac.
private struct SpeechWayNote: View {
    @ObservedObject var ears: EarSettings

    var body: some View {
        switch ears.way {
        case nil: EmptyView()
        case .onThisMac: Text(HearingWords.onThisMac).panelCaption()
        case .notAtAll: ShortcutNote(text: HearingWords.notAtAll(ears.choice.language)) { FailedMark() }
        case .throughApple(let language):
            VStack(alignment: .leading, spacing: 8) {
                ShortcutNote(text: HearingWords.throughApple(ListeningLanguage.name(of: language))) { InkDot(color: Theme.apricot) }
                Group {
                    Button("Open Dictation settings", action: ears.openSettings).buttonStyle(PillStyle(seed: "Dictation"))
                    if let problem = ears.problem { Text(problem).panelCaption() }
                }
                .padding(.leading, MarkColumn.width + MarkColumn.gap)
            }
        }
    }
}

/// What the section says.
@MainActor
enum HearingWords {
    static let automatic = "Automatic"
    static let onThisMac = "Your voice stays on this Mac."

    static func automaticMicrophone(_ standard: InputMicrophone?) -> String {
        standard.map { "\(automatic) (\(item($0)))" } ?? automatic
    }

    static func item(_ microphone: InputMicrophone) -> String {
        microphone.isWireless ? "\(microphone.name), takes a second to start" : microphone.name
    }

    /// The menu above it has its name.
    static func missing(_ ears: EarSettings) -> String? {
        guard ears.missingMicrophone != nil else { return nil }
        return "Not connected." + (ears.standard.map { " Until it is, Wisp listens with \($0.name)." } ?? "")
    }

    static func automaticLanguage(_ ears: EarSettings) -> String {
        guard ears.choice.language == nil else { return automatic }
        switch ears.way {
        case .onThisMac(let language), .throughApple(let language): return "\(automatic) (\(ListeningLanguage.name(of: language)))"
        case .notAtAll, nil: return automatic
        }
    }

    static func throughApple(_ name: String) -> String {
        "For \(name), your voice goes to Apple. Add \(name) under Dictation to keep it on this Mac."
    }

    static func notAtAll(_ chosen: String?) -> String {
        guard let chosen else { return "macOS cannot listen for any of your languages. Choose another one." }
        return "macOS cannot listen for \(ListeningLanguage.name(ofID: chosen)) any more. Choose another language."
    }
}
