import SwiftUI
import WispCore
import WispEars

/// Who turns the voice into text.
struct EarRow: View {
    @ObservedObject var ears: EarSettings
    @ObservedObject var model: EarModel

    var body: some View {
        SettingRow(title: "Hearing") {
            InkMenu(title: "Hearing", value: ears.choice.hearsWithMac ? EarWords.mac : EarWords.own) { EarItems(ears: ears) }.help(EarWords.credit)
        }
        if let note = EarWords.note(ears, model) { Text(note).panelCaption() }
    }
}

/// What is in the menu for hearing.
struct EarItems: View {
    @ObservedObject var ears: EarSettings

    var body: some View {
        MenuLine(title: EarWords.own, isChosen: !ears.choice.hearsWithMac) { ears.hear(withMac: false) }
        MenuLine(title: EarWords.mac, isChosen: ears.choice.hearsWithMac) { ears.hear(withMac: true) }
    }
}

/// How far the model is, and what stopped it. There only while macOS has to listen although the other one was chosen.
struct EarNotice: View {
    @ObservedObject var model: EarModel

    var body: some View {
        switch model.status {
        case .off, .ready, .unsupported: EmptyView()
        case .downloading(let share):
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: share).tint(Theme.coral).accessibilityLabel("Download for hearing")
                Text("Fetching Parakeet to hear you better, \(share.formatted(.percent.precision(.fractionLength(0)))) of \(Self.size). macOS listens until it is here.")
                    .panelCaption()
            }
        case .preparing: Text("Getting Parakeet ready. The first time takes about half a minute.").panelCaption()
        case .failed(let reason):
            HStack(spacing: 10) {
                Text("\(reason) \(EarWords.meanwhile)").panelCaption()
                Spacer(minLength: 0)
                Button("Try again", action: model.tryAgain).buttonStyle(PillStyle())
            }
        }
    }

    private static let size = EarFileList.european.downloadSize.formatted(.byteCount(style: .file))
}

@MainActor
enum EarWords {
    static let own = "Parakeet", mac = "macOS"
    static let meanwhile = "macOS listens."
    static let credit = "Parakeet by NVIDIA, and Parakeet Ultra by moondream (CC BY 4.0). They run on this Mac."

    /// Why macOS listens although Parakeet is chosen, if that will stay so.
    static func note(_ ears: EarSettings, _ model: EarModel) -> String? {
        guard !ears.choice.hearsWithMac else { return nil }
        if case .unsupported(let reason) = model.status { return "\(reason) \(meanwhile)" }
        guard let language = ears.listensFor, let code = language.language.languageCode?.identifier, !Parakeet.languages.contains(code) else { return nil }
        return "Parakeet does not know \(ListeningLanguage.name(of: language)), so macOS listens."
    }
}
