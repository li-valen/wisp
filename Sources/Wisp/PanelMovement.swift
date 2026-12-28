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

    /// As high as a switch. With a box around it, as for the voice, all of More would not fit on a 14 inch display.
    var body: some View {
        HStack(spacing: 10) {
            Text(Self.title).frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            Menu {
                ForEach(MotionSetting.allCases, id: \.self) { choice in
                    MenuLine(title: choice.title, isChosen: setting.wrappedValue == choice) { setting.wrappedValue = choice }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(setting.wrappedValue.title).panelCaption()
                    InkGlyphView(glyph: .updown, side: 15)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(Self.title)
            .accessibilityValue(setting.wrappedValue.title)
        }
        .help("Boards such as a matrix that bends the plane can move. The finished picture is always there first. You can also say “animate it”, “pause” or “play it again”.")
    }

    private var setting: Binding<MotionSetting> {
        Binding { MotionSetting(saved: saved) } set: { choice in
            saved = choice.rawValue
            drawings.motionChanged()
        }
    }
}
