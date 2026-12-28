import Combine
import WispCore

/// When the list of questions opens and when it goes, and what a click in it does. It knows no window, so tests can use it.
///
/// The list has the keyboard while it is open. So it makes way for a question and for the first step of a task, and Escape closes it before anything else.
/// Later in a task it can be opened again.
@MainActor
final class DiaryDoor {
    /// Nil while the list is closed.
    private(set) var model: DiaryModel?
    private let state: AppState
    private let onOpen: (DiaryModel) -> Void
    private let onClose: () -> Void
    private let onAsk: () -> Void
    private var watches: Set<AnyCancellable> = []

    /// Make it after the window of the shelf, because both want to hear of Escape.
    /// - Parameter onAsk: Called once a question is back in the question field, to show that.
    init(state: AppState, onOpen: @escaping (DiaryModel) -> Void, onClose: @escaping () -> Void, onAsk: @escaping () -> Void) {
        (self.state, self.onOpen, self.onClose, self.onAsk) = (state, onOpen, onClose, onAsk)
        state.diary.onShow = { [weak self] in self?.open() }
        // While a board is open, macOS hands Escape to the boards and not to the list, so they ask here first.
        let closesShelf = state.drawings.closesShelf
        state.drawings.closesShelf = { [weak self] in self?.model?.handle(.close) ?? closesShelf() }
        state.$phase.sink { [weak self] in if $0 == .listening { self?.close() } }.store(in: &watches)
        // What Wisp types would land in the search field, for a task and for a short command.
        state.drawings.$isActing.sink { [weak self] in if $0 { self?.close() } }.store(in: &watches)
        state.diary.$isOn.sink { [weak self] in if !$0 { self?.close() } }.store(in: &watches)
    }

    func open() {
        close()
        let model = DiaryModel(state: state)
        model.onClose = { [weak self] in self?.close() }
        model.onAsk = { [weak self] in self?.ask($0) }
        self.model = model
        onOpen(model)
    }

    func close() {
        guard model != nil else { return }
        model = nil
        state.diary.endUndo()
        onClose()
    }

    private func ask(_ question: String) {
        close()
        state.typed.put(question)
        onAsk()
    }
}
