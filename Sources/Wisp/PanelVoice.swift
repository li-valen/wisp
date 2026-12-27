import SwiftUI

/// Who answers and how fast, and how far the natural voice is.
struct VoiceSection: View {
    @ObservedObject var voice: NaturalVoice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Voice", selection: name) {
                ForEach(VoiceName.allCases, id: \.self) { Text($0.displayName).tag(VoiceName?.some($0)) }
                Divider()
                Text("macOS voice").tag(VoiceName?.none)
            }
            .pickerStyle(.menu)
            HStack(spacing: 8) {
                Text("Speed")
                Slider(value: speed, in: VoiceStyle.speeds, step: VoiceStyle.speedStep)
                    .accessibilityLabel("Speed")
                    .accessibilityValue(pace)
                Text(pace).monospacedDigit().accessibilityHidden(true)
            }
            state
        }
    }

    @ViewBuilder private var state: some View {
        switch voice.status {
        case .off, .ready:
            EmptyView()
        case .downloading(let share):
            ProgressView(value: share).tint(Theme.coral).accessibilityLabel("Voice download")
            Text("Fetching the natural voice, \(share.formatted(.percent.precision(.fractionLength(0)))) of "
                + "\(Self.size). The macOS voice answers until it is here.").panelCaption()
        case .preparing:
            Text("Getting the natural voice ready. The first time takes about half a minute.").panelCaption()
        case .unsupported(let reason):
            Text("\(reason) \(Self.meanwhile)").panelCaption()
        case .failed(let reason):
            HStack(spacing: 10) {
                Text("\(reason) \(Self.meanwhile)").panelCaption()
                Spacer(minLength: 0)
                Button("Try again", action: voice.tryAgain).buttonStyle(PillStyle())
            }
        }
    }

    private static let meanwhile = "The macOS voice answers."
    private static let size = VoiceStore.downloadSize.formatted(.byteCount(style: .file))

    private var name: Binding<VoiceName?> {
        Binding { voice.style.name } set: { voice.use(VoiceStyle(name: $0, speed: voice.style.speed)) }
    }

    private var speed: Binding<Double> {
        Binding { voice.style.speed } set: { voice.use(VoiceStyle(name: voice.style.name, speed: $0)) }
    }

    private var pace: String { voice.style.speed.formatted(.number.precision(.fractionLength(2))) + "×" }
}
