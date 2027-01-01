import SwiftUI
import WispCanvas
import WispCore

/// The part that never scrolls. The question field and its buttons come first and above everything that can change its height, so they
/// are always in the same place: the second click on the microphone lands where the first did.
struct PanelTop: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: Permissions
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelHeader(state: state, onClose: onClose)
            VStack(alignment: .leading, spacing: 9) {
                AskSection(state: state, typed: state.typed, isEnabled: state.canAsk)
                StatusSection(state: state, permissions: permissions, slips: state.drawings.workSlips)
            }
        }
    }
}

private struct PanelHeader: View {
    let state: AppState
    let onClose: () -> Void

    private static let ember = EmberDrawing(size: CGSize(width: 21, height: 28), weight: 1.8)
    private static let crossRoom: CGFloat = 24
    /// Between the ink of the cross and the edge of its button, so that the ink ends where everything else does.
    private static let crossInset: CGFloat = 7.4

    var body: some View {
        HStack(alignment: .top, spacing: MarkColumn.gap) {
            EmberArt(drawing: Self.ember, ink: Theme.ink.ink.color).markColumn().accessibilityHidden(true)
            Text("Wisp")
                .font(Theme.titleFont)
                .overlay(alignment: .bottomLeading) {
                    InkSwash().fill(Theme.ink.accent.color).frame(width: 34, height: 5).offset(y: 4).accessibilityHidden(true)
                }
            Spacer()
            MoreButton(state: state)
            Button(action: onClose) {
                InkGlyphView(glyph: .cross, side: 17).frame(width: Self.crossRoom, height: Self.crossRoom).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -Self.crossInset)
            .accessibilityLabel("Close")
        }
    }
}

// MARK: - Asking

private struct AskSection: View {
    @ObservedObject var state: AppState
    @ObservedObject var typed: TypedQuestion
    let isEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            InkTextField(hint: "Type a question", text: $typed.text, seed: "question", calls: typed.calls, onSubmit: ask).disabled(!isEnabled)
            HStack(spacing: 8) {
                if state.connection.kind == .other { OtherModelMenu(state: state) } else { ModelMenu(model: $state.model) }
                TalkButton(isOn: state.isTalking, onPress: state.clickMicrophone).disabled(!isEnabled)
                ShotButton(onPress: state.shootFromPanel)
                Button("Ask", action: ask)
                    .buttonStyle(PillStyle(isProminent: !state.isTalking, seed: "Ask"))  // the microphone is coral then
                    .disabled(!isEnabled || typed.isBlank && !state.isTalking)
            }
            PutAsideRow(typed: typed)
            if state.connection.kind != .other { ProofTip(proofs: state.ownProofs, model: state.model) }
        }
    }

    private func ask() {
        if state.endTalk() { return }
        if let question = typed.take() { state.ask(question) }
    }
}

// MARK: - The status

/// One line for everything usual, right above the answer that it is about.
private struct StatusSection: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: Permissions
    /// `wordsAtWork` changes with it.
    @ObservedObject var slips: WorkSlips

    /// Above and below the text, so that a line is as high as a button, and nothing moves when one comes or goes.
    private static let inset: CGFloat = 5

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: MarkColumn.gap) {
            // Its middle goes where the middle of a lowercase letter is.
            mark.markColumn().accessibilityHidden(true).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Self.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action, action: act).buttonStyle(PillStyle(seed: action))
            }
        }
    }

    private func act() { if isHandsFree { state.endHandsFree() } else if isAway { state.showCompanion() } else { state.cancel() } }

    /// It listens by itself, and nothing else is going on.
    private var isHandsFree: Bool { state.isHandsFree && state.phase == .idle }

    /// Hidden, and nothing is going on.
    private var isAway: Bool { state.isHidden && state.phase == .idle }

    private var message: String {
        switch state.phase {
        case .idle:
            if isHandsFree { return state.wordsForListening }
            return state.notice ?? (state.isHidden && state.canAsk ? "Wisp is hidden." : nil) ?? IdleMessage.text(
                permissions: permissions, shortcut: state.shortcut, connection: state.connection, shortcutName: state.shortcutName, isRoomy: !state.isShowingMore
            )
        case .listening: return state.isTalking ? "Listening. Click again to ask." : "Listening"
        case .thinking where state.isActing, .speaking where state.isActing:
            return state.wordsAtWork
        case .thinking: return state.notice ?? "Looking at your screen"
        case .speaking: return state.notice ?? "Answering"
        case .failed(let reason): return reason
        }
    }

    private var action: String? {
        switch state.phase {
        case .idle: return isHandsFree ? "Stop" : isAway ? "Come back" : nil
        case .listening where state.isTalking: return "Cancel"
        case .listening, .thinking, .speaking: return "Stop"
        case .failed: return "Dismiss"
        }
    }

    @ViewBuilder private var mark: some View {
        switch StatusMark(state) {
        case .ready: InkDot(color: Theme.sage)
        case .active: InkDot(color: Theme.coral)
        case .needsYou: InkDot(color: Theme.apricot)
        case .failed: FailedMark()
        }
    }
}
