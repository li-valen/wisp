import SwiftUI

/// Who answers and how fast.
struct VoiceSection: View {
    @ObservedObject var voice: NaturalVoice
    /// Called when another voice or speed was chosen.
    var onChoice: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: MoreSpace.line) {
            SettingRow(title: "Voice") { InkMenu(title: "Voice", value: voice.style.name?.displayName ?? Self.macVoice) { voices } }
            SettingRow(title: "Speed") {
                HStack(spacing: 8) {
                    InkSlider(title: "Speed", value: speed, range: VoiceStyle.speeds, step: VoiceStyle.speedStep, reading: pace)
                    Text(pace).monospacedDigit().accessibilityHidden(true)
                }
            }
            if case let .unsupported(reason) = voice.status { Text("\(reason) \(VoiceNotice.meanwhile)").panelCaption() }
        }
    }

    private static let macVoice = "macOS voice"

    @ViewBuilder private var voices: some View {
        ForEach(VoiceName.allCases, id: \.self) { line($0.displayName, $0) }
        Divider()
        line(Self.macVoice, nil)
    }

    private func line(_ title: String, _ name: VoiceName?) -> some View {
        MenuLine(title: title, isChosen: voice.style.name == name) { choose(VoiceStyle(name: name, speed: voice.style.speed)) }
    }

    private var speed: Binding<Double> {
        Binding { voice.style.speed } set: { choose(VoiceStyle(name: voice.style.name, speed: $0)) }
    }

    private func choose(_ style: VoiceStyle) {
        guard style != voice.style else { return }
        voice.use(style)
        onChoice()
    }

    private var pace: String { voice.style.speed.formatted(.number.precision(.fractionLength(2))) + "×" }
}

/// How far the natural voice is, and what stopped it. There only while the macOS voice has to answer although another one was chosen.
struct VoiceNotice: View {
    @ObservedObject var voice: NaturalVoice

    var body: some View {
        switch voice.status {
        case .off, .ready, .unsupported:
            EmptyView()
        case .downloading(let share):
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: share).tint(Theme.coral).accessibilityLabel("Voice download")
                Text("Fetching the natural voice, \(share.formatted(.percent.precision(.fractionLength(0)))) of "
                    + "\(Self.size). The macOS voice answers until it is here.").panelCaption()
            }
        case .preparing:
            Text("Getting the natural voice ready. The first time takes about half a minute.").panelCaption()
        case .failed(let reason):
            HStack(spacing: 10) {
                Text("\(reason) \(Self.meanwhile)").panelCaption()
                Spacer(minLength: 0)
                Button("Try again", action: voice.tryAgain).buttonStyle(PillStyle())
            }
        }
    }

    static let meanwhile = "The macOS voice answers."
    private static let size = VoiceStore.downloadSize.formatted(.byteCount(style: .file))
}
