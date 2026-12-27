import SwiftUI
import WispCanvas
import WispCore

// MARK: - Choices

/// Two or more choices side by side in one inked box, with marker on the one that is on.
struct InkSegments<Value: Hashable>: View {
    let title: String
    let choices: [(value: Value, name: String)]
    @Binding var selection: Value

    private static var radius: CGFloat { 10 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { choice in
                Button { selection = choice.value } label: { segment(choice.name, isOn: choice.value == selection) }
                    .buttonStyle(.plain)
            }
        }
        .background {
            InkPatch(radius: Self.radius).fill(Theme.ink.card.color)
            InkFrame(radius: Self.radius, pen: Pen(weight: 1.4), seed: title).fill(Theme.ink.ink.color)
        }
        // VoiceOver gets the system's own control, which says how many choices there are and which one is on.
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.value) { Text($0.name).tag($0.value) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func segment(_ name: String, isOn: Bool) -> some View {
        Text(name)
            .font(.system(size: 12.5, weight: isOn ? .semibold : .medium))
            .foregroundStyle(isOn ? Theme.ink.onTint.color : Theme.ink.ink.color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background {
                if isOn {
                    InkPatch(radius: 7).fill(Theme.ink.apricot.tint.color).padding(3.5).offset(x: 0.5, y: 0.6)
                    // Next to the line of the box, so this one keeps to itself.
                    InkFrame(radius: 7, pen: Pen(weight: 1.1, wobble: 0.4, overshoot: 4, drift: 0.2), seed: name)
                        .fill(Theme.ink.ink.color).padding(3.5)
                }
            }
            .contentShape(Rectangle())
    }
}

/// An inked switch, with sage marker while it is on. The system's own one turns grey as soon as the panel is not the key window.
struct InkSwitchStyle: ToggleStyle {
    private static let size = CGSize(width: 30, height: 17)
    private static let knob: CGFloat = 11

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                configuration.label.foregroundStyle(Theme.ink.ink.color)
                face(isOn: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver gets the system's own switch, which says what it is and whether it is on.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }

    private func face(isOn: Bool) -> some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            InkPatch(radius: Self.size.height / 2).fill(isOn ? Theme.sage : Theme.ink.card.color).offset(x: 0.8, y: 1.1)
            InkFrame(radius: Self.size.height / 2, pen: Pen(weight: 1.3), seed: "switch").fill(Theme.ink.ink.color)
            InkDot(color: Theme.ink.card.color, side: Self.knob).padding(.horizontal, (Self.size.height - Self.knob) / 2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// The model picker: a system menu behind an inked box.
struct ModelMenu: View {
    @Binding var model: ClaudeModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Model").accessibilityHidden(true)
            Menu {
                Picker("Model", selection: $model) {
                    ForEach(ClaudeModel.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(model.displayName).frame(maxWidth: .infinity, alignment: .leading)
                    InkGlyphView(glyph: .updown, side: 15)
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(InkMenuStyle())
            .accessibilityLabel("Model")
            .accessibilityValue(model.displayName)
        }
    }
}

struct InkMenuStyle: ButtonStyle {
    /// Gives each box a line of its own.
    var seed = "model"
    private static let radius: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.ink.ink.color)
            .padding(.leading, 9)
            .padding(.trailing, 6)
            .padding(.vertical, 5)
            .background {
                InkPatch(radius: Self.radius).fill(Theme.ink.card.color).offset(x: 0.8, y: 1.1)
                InkFrame(radius: Self.radius, pen: Pen(weight: 1.3), seed: seed).fill(Theme.ink.ink.color)
            }
            .contentShape([.interaction, .focusEffect], Rectangle())
    }
}
