import SwiftUI
import WispVisuals

/// Whether what moves on a board does so by itself. The finished picture is there either way.
struct MovementRow: View {
    private static let title = "Movement"

    let drawings: Drawings
    @AppStorage private var saved: String?

    init(drawings: Drawings, defaults: UserDefaults) {
        self.drawings = drawings
        _saved = AppStorage(MotionSetting.key, store: defaults)
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(Self.title).accessibilityHidden(true)
            Menu {
                Picker(Self.title, selection: setting) {
                    ForEach(MotionSetting.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(setting.wrappedValue.title).frame(maxWidth: .infinity, alignment: .leading)
                    InkGlyphView(glyph: .updown, side: 15)
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(InkMenuStyle(seed: Self.title))
            .accessibilityLabel(Self.title)
            .accessibilityValue(setting.wrappedValue.title)
        }
        .help("A few boards can move, such as a matrix that bends the plane. The finished picture is always there first.")
    }

    private var setting: Binding<MotionSetting> {
        Binding { MotionSetting(saved: saved) } set: { choice in
            saved = choice.rawValue
            drawings.motionChanged()
        }
    }
}
