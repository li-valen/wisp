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

/// A line with a knob, inked like the switches: sage up to where it stands.
struct InkSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// What VoiceOver says it stands at.
    let reading: String

    private static let track: CGFloat = 6
    private static let knob: CGFloat = 15

    var body: some View {
        GeometryReader { room in
            let place = share * (room.size.width - Self.knob)
            ZStack(alignment: .leading) {
                InkPatch(radius: Self.track / 2).fill(Theme.ink.card.color).frame(height: Self.track)
                InkPatch(radius: Self.track / 2).fill(Theme.sage).frame(width: place + Self.knob / 2, height: Self.track)
                InkFrame(radius: Self.track / 2, pen: Pen(weight: 1.2, wobble: 0.4), seed: title).fill(Theme.ink.ink.color).frame(height: Self.track)
                InkDot(color: Theme.ink.card.color, side: Self.knob).offset(x: place)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { move(to: $0.location.x, of: room.size.width) })
        }
        .frame(height: 20)
        // VoiceOver gets the system's own slider, which it can move.
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: step) { Text(title) }.accessibilityValue(reading)
        }
    }

    private var share: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    private func move(to x: CGFloat, of width: CGFloat) {
        let next = Self.value(at: (x - Self.knob / 2) / max(width - Self.knob, 1), of: range, step: step)
        if next != value { value = next }
    }

    /// The step that is nearest to a place on the line.
    static func value(at share: Double, of range: ClosedRange<Double>, step: Double) -> Double {
        let steps = (min(max(share, 0), 1) * (range.upperBound - range.lowerBound) / step).rounded()
        // Whole hundredths, or a step would not be the number that is saved.
        return min(((range.lowerBound + steps * step) * 100).rounded() / 100, range.upperBound)
    }
}

// MARK: - Menus

/// The model picker.
struct ModelMenu: View {
    @Binding var model: ClaudeModel

    var body: some View {
        InkMenu(title: "Model", value: model.displayName) {
            ForEach(ClaudeModel.allCases, id: \.self) { item in
                MenuLine(title: item.displayName, isChosen: item == model) { model = item }
            }
        }
        .help("The model that answers")
    }
}

/// A system menu behind an inked box.
struct InkMenu<Content: View>: View {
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

/// With a tick if it is the chosen one. Pickers would put lines around each group of their own.
struct MenuLine: View {
    let title: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View { Toggle(title, isOn: Binding { isChosen } set: { _ in choose() }) }
}

struct InkMenuStyle: ButtonStyle {
    /// Gives each box a line of its own.
    let seed: String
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
