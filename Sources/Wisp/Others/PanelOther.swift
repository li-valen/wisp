import SwiftUI
import WispCanvas
import WispCore

/// Whose model answers, where it is, its key and its name. Only what is still missing takes room.
struct OtherSection: View {
    @ObservedObject var state: AppState
    /// Whether this is what the user should do next.
    let isNext: Bool

    private var other: OtherState { state.connection.other }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingRow(title: "Provider") {
                InkMenu(title: "Provider", value: other.provider.name) {
                    ForEach(OtherProvider.allCases, id: \.self) { item in
                        MenuLine(title: item.name, isChosen: item == other.provider) { state.useOther(item) }
                    }
                }
            }
            if other.provider == .own { AddressRow(state: state).id(other.ownAddress?.place) }
            if other.address != nil {
                if other.provider.keyUse != .none { OtherKeyRow(state: state, isNext: isNext).id(other.address?.place) }
                if other.provider.keyUse != .needed || other.key != .missing { ModelRows(state: state).id(other.address?.place) }
            }
            Text(other.whereItGoes).panelCaption()
        }
    }
}

extension OtherState {
    /// Who gets the pictures, in a sentence.
    var whereItGoes: String {
        switch provider {
        case .openAI: "Your questions and pictures go to OpenAI, and not to Anthropic."
        case .openRouter: "Your questions and pictures go to OpenRouter, which hands them to whoever runs the model."
        case .gemini: "Your questions and pictures go to Google, and not to Anthropic. With a key that is not billed, Google may use them and have people read them."
        case .ollama: "Stays on this Mac, unless you choose one of Ollama's cloud models. Set the context length in Ollama to 64,000 or more."
        case .lmStudio: "Stays on this Mac. Load the model with a context of 64,000 tokens or more, if it can."
        case .own: address.map { $0.isOnThisMac ? "Your questions and pictures go to the server on this Mac." : "Your questions and pictures go to \($0.host), and not to Anthropic." }
            ?? "Any server that speaks OpenAI's chat completions."
        }
    }
}

// MARK: - An address of their own

private struct AddressRow: View {
    @ObservedObject var state: AppState
    @State private var draft: String

    init(state: AppState) {
        self.state = state
        _draft = State(initialValue: state.connection.other.ownAddress?.url.absoluteString ?? "")
    }

    var body: some View {
        HStack(spacing: 8) {
            InkTextField(hint: "https://example.com/v1", text: $draft, seed: "address", onSubmit: use)
            Button("Use", action: use)
                .buttonStyle(PillStyle(seed: "Use"))
                .accessibilityLabel("Use this address")
                .disabled(draft.isEmpty || draft == state.connection.other.ownAddress?.url.absoluteString)
        }
    }

    private func use() { _ = state.useOther(address: draft) }
}

// MARK: - The key

private struct OtherKeyRow: View {
    @ObservedObject var state: AppState
    let isNext: Bool
    @State private var draft = ""
    @State private var isChecking = false

    private var other: OtherState { state.connection.other }

    var body: some View {
        switch other.key {
        case .reading: Text("Asking the Keychain for your key\u{2026}")
        case .saved: savedRow("Key is saved")
        case let .unreadable(reason):
            savedRow("Key cannot be read", isUsable: false)
            Text(reason).panelCaption()
            entryRow
        case .missing:
            entryRow
            Text("Kept in your Keychain and sent only to \(other.address?.host ?? "").").panelCaption()
            if let page = other.provider.keyPage {
                LinkPill(title: "Get a key from \(other.provider == .gemini ? "Google" : other.provider.name)", address: page, isProminent: isNext && draft.isEmpty, onFailure: state.fail)
            }
        }
    }

    private var entryRow: some View {
        HStack(spacing: 8) {
            InkTextField(
                hint: other.provider.keyUse == .needed ? "\(other.provider.name) key" : "Key, if it needs one", text: $draft, isSecret: true, seed: "other key", onSubmit: save
            )
            Button(isChecking ? "Asking\u{2026}" : "Save", action: save)
                .buttonStyle(PillStyle(isProminent: other.provider.keyUse == .needed, seed: "Save"))
                .disabled(draft.isEmpty || isChecking)
        }
    }

    @ViewBuilder private func savedRow(_ text: String, isUsable: Bool = true) -> some View {
        HStack(spacing: 8) {
            if state.rows.question == .removeOtherKey {
                Text("Remove this key?").frame(maxWidth: .infinity, alignment: .leading)
                Button("Keep") { state.rows.question = nil }.buttonStyle(PillStyle(seed: "Keep"))
                Button("Remove", action: remove).buttonStyle(PillStyle(isProminent: true, seed: "Remove"))
            } else {
                MarkRow(text: text, isDone: isUsable)
                Button("Remove") { state.rows.question = .removeOtherKey }.buttonStyle(PillStyle(seed: "Remove"))
            }
        }
    }

    private func save() {
        guard !draft.isEmpty, !isChecking else { return }
        isChecking = true
        Task { [key = draft] in
            // One that is refused stays in the field, to be corrected, and so does what was typed meanwhile.
            if await state.saveOtherKey(key), draft == key { draft = "" }
            isChecking = false
        }
    }

    private func remove() {
        state.rows.question = nil
        state.removeOtherKey()
    }
}

// MARK: - The model

private struct ModelRows: View {
    @ObservedObject var state: AppState
    @State private var draft = ""

    private var other: OtherState { state.connection.other }

    var body: some View {
        SettingRow(title: "Model") { OtherModelMenu(state: state) }
        HStack(spacing: 8) {
            InkTextField(hint: "Or type its exact name", text: $draft, seed: "model name", onSubmit: use)
            Button("Use", action: use).buttonStyle(PillStyle(seed: "Use")).accessibilityLabel("Use this model").disabled(draft.isEmpty)
        }
        if let words { Text(words).panelCaption() }
    }

    private var words: String? {
        if other.model?.seesPictures == false { return other.missing?.errorDescription }
        switch other.list {
        case .none: return nil
        case .loading: return "Asking for the list of models\u{2026}"
        case let .failed(reason): return reason
        case let .loaded(models): return models.isEmpty ? "There is no model yet. Fetch one in \(other.provider.name) first." : nil
        }
    }

    private func use() {
        state.useOther(model: draft)
        draft = ""
    }
}

/// The models of the provider. Beside the microphone it stands where Claude's are otherwise.
struct OtherModelMenu: View {
    @ObservedObject var state: AppState

    /// From here on they are sorted by who made them, if their names say it.
    private static let longList = 30

    private var other: OtherState { state.connection.other }

    var body: some View {
        InkMenu(title: "Model", value: other.model.map { $0.name ?? $0.id } ?? "Choose a model") {
            let models = other.list.offered, makers = Self.makers(of: models)
            if makers.isEmpty { lines(models) } else {
                ForEach(makers, id: \.name) { maker in Menu(maker.name) { lines(maker.models) } }
            }
            if let model = other.model, !models.contains(where: { $0.id == model.id }) { MenuLine(title: model.id, isChosen: true) {} }
            Divider()
            Button(other.list == .none ? "Get the list of models" : "Get the list again", action: state.connector.others.loadModels)
                .disabled(other.address == nil || other.provider.keyUse == .needed && other.key == .missing)
        }
        .help("The model that answers")
    }

    private func lines(_ models: [OtherModel]) -> some View {
        ForEach(models, id: \.id) { item in MenuLine(title: item.name ?? item.id, isChosen: item.id == other.model?.id) { state.useOther(model: item.id) } }
    }

    /// Empty for a list that is short enough, or that has no makers in it.
    static func makers(of models: [OtherModel]) -> [(name: String, models: [OtherModel])] {
        guard models.count > longList, models.allSatisfy({ $0.id.contains("/") }) else { return [] }
        return Dictionary(grouping: models) { String($0.id.prefix { $0 != "/" }) }.map { ($0.key, $0.value) }.sorted { $0.name < $1.name }
    }
}
