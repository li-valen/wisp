import SwiftUI
import WispCanvas
import WispCore

// MARK: - Text fields

extension View {
    /// Puts a text field into an inked box, which turns coral while it takes typing.
    func inkField(seed: String) -> some View { modifier(InkField(seed: seed)) }
}

private struct InkField: ViewModifier {
    let seed: String
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background { FieldFace(isFocused: isFocused, isEnabled: isEnabled, seed: seed) }
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
    }
}

/// The box of a text field.
struct FieldFace: View {
    var isFocused = false
    var isEnabled = true
    let seed: String
    @Environment(\.ink) private var ink

    private static let radius: CGFloat = 8

    var body: some View {
        ZStack {
            if isEnabled { InkPatch(radius: Self.radius).fill(ink.card.color).offset(x: 0.8, y: 1.1) }
            if isFocused { InkFrame(radius: Self.radius, pen: Pen(weight: 4.6), seed: seed).fill(ink.accent.opacity(0.5).color) }
            InkFrame(radius: Self.radius, pen: Pen(weight: 1.3), seed: seed).fill(line.color)
        }
    }

    private var line: InkColor {
        if !isEnabled { return ink.softInk.opacity(0.7) }
        return isFocused ? ink.coral.ink : ink.ink
    }
}

extension CanvasTheme {
    /// The hint in an empty text field. The system's own is too faint on paper.
    func hint(_ text: String) -> Text { Text(text).foregroundColor(softInk.color) }
}

// MARK: - Choices

/// Two or more choices side by side in one inked box, with marker on the one that is on.
struct InkSegments<Value: Hashable>: View {
    let title: String
    let choices: [(value: Value, name: String)]
    @Binding var selection: Value
    @Environment(\.ink) private var ink

    private static var radius: CGFloat { 10 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { choice in
                Button { selection = choice.value } label: { segment(choice.name, isOn: choice.value == selection) }
                    .buttonStyle(.plain)
            }
        }
        .background {
            InkPatch(radius: Self.radius).fill(ink.card.color)
            InkFrame(radius: Self.radius, pen: Pen(weight: 1.4), seed: title).fill(ink.ink.color)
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
            .foregroundStyle(isOn ? ink.onTint.color : ink.ink.color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background {
                if isOn {
                    InkPatch(radius: 7).fill(ink.apricot.tint.color).padding(3.5).offset(x: 0.5, y: 0.6)
                    // Next to the line of the box, so this one keeps to itself.
                    InkFrame(radius: 7, pen: Pen(weight: 1.1, wobble: 0.4, overshoot: 4, drift: 0.2), seed: name)
                        .fill(ink.onTint.color).padding(3.5)
                }
            }
            .contentShape(Rectangle())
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

private struct InkMenuStyle: ButtonStyle {
    @Environment(\.ink) private var ink

    private static let radius: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ink.ink.color)
            .padding(.leading, 9)
            .padding(.trailing, 6)
            .padding(.vertical, 5)
            .background {
                InkPatch(radius: Self.radius).fill(ink.card.color).offset(x: 0.8, y: 1.1)
                InkFrame(radius: Self.radius, pen: Pen(weight: 1.3), seed: "model").fill(ink.ink.color)
            }
            .contentShape([.interaction, .focusEffect], Rectangle())
    }
}
