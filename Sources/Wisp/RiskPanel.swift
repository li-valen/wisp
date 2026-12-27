import AppKit
import SwiftUI
import WispHandsCore

/// Asks before a step that sends, deletes for good, pays or hands in personal details. It takes the keyboard without making Wisp the
/// active app: Return is yes, Escape is no. It is gone before the answer goes back, so nothing is typed into it. A Return that was still
/// meant for the text that the person is typing somewhere else does not count, and neither does a click in the first moment: see `AnswerKeys`.
/// It comes up on the screen on which the step would happen.
///
/// Only `Senses.live` has it. No test may open it.
@MainActor
final class RiskPanel {
    private var window: RiskWindow?
    private var answer: CheckedContinuation<Bool, Never>?

    /// False for no, and when the task is stopped meanwhile.
    func ask(_ question: RiskQuestion) async -> Bool {
        close(with: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                guard !Task.isCancelled else { return answer.resume(returning: false) }
                self.answer = answer
                show(question)
            }
        } onCancel: {
            Task { @MainActor in self.close(with: false) }
        }
    }

    private func show(_ question: RiskQuestion) {
        let window = RiskWindow(RiskQuestionView(text: question.text) { [weak self] in self?.clicked(isYes: $0) })
        window.onAnswer = { [weak self] in self?.close(with: $0) }
        self.window = window
        let place = Self.place(of: question, pointer: NSEvent.mouseLocation, mainHeight: TaskCamera.mainHeight)
        let screen = NSScreen.screens.first { NSMouseInRect(place, $0.frame, false) } ?? NSScreen.main
        if let screen { window.setFrameOrigin(RiskWindow.origin(for: window.frame.size, in: screen.visibleFrame)) }
        window.makeKeyAndOrderFront(nil)
    }

    /// Where somebody looks who watches the step. A button is mostly pressed without the mouse, so that can be on another screen.
    static func place(of question: RiskQuestion, pointer: CGPoint, mainHeight: CGFloat) -> CGPoint {
        question.place.map { QuartzSpace.flipped($0, mainHeight: mainHeight) } ?? pointer
    }

    private func clicked(isYes: Bool) {
        if isYes, window?.takesClick == false { return }
        close(with: isYes)
    }

    private func close(with isYes: Bool) {
        // One of its own buttons may be what closes it, so it stays alive until that click is over.
        if let window { DispatchQueue.main.async { window.close() } }
        window?.orderOut(nil)
        window = nil
        answer?.resume(returning: isYes)
        answer = nil
    }
}

private final class RiskWindow: KeyablePanel {
    private static let returnKeys: Set<UInt16> = [36, 76]
    /// How far up it stands, of the room that is left.
    private static let height = 0.7

    var onAnswer: ((Bool) -> Void)?
    private var keys: AnswerKeys
    var takesClick: Bool { keys.takesClick(at: ProcessInfo.processInfo.systemUptime) }

    init(_ view: RiskQuestionView) {
        let now = ProcessInfo.processInfo.systemUptime
        // How long ago the last key was, and not which one. That needs no permission.
        let sinceLastKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        keys = AnswerKeys(shownAt: now, lastKeyAt: now - sinceLastKey)
        let content = NSHostingView(rootView: view)
        let frame = CGRect(origin: .zero, size: content.fittingSize)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = content
        title = "Wisp asks"
        appearance = NSAppearance(named: .aqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .modalPanel  // over the boards
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        onCancel = { [weak self] in self?.onAnswer?(false) }
    }

    static func origin(for size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(x: (area.midX - size.width / 2).rounded(), y: (area.minY + (area.height - size.height) * height).rounded())
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = Self.returnKeys.contains(event.keyCode)
        let (next, isYes) = keys.pressing(isReturn: isReturn, isRepeat: event.isARepeat, at: event.timestamp)
        keys = next
        if isYes { onAnswer?(true) }
        if !isReturn { super.keyDown(with: event) }
    }
}

/// The question on a sheet of the same paper as the panel and the boards.
struct RiskQuestionView: View {
    static let width: CGFloat = 320
    private static let margin: CGFloat = 18

    let text: String
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: MarkColumn.gap) {
                InkDot(color: Theme.apricot).markColumn().accessibilityHidden(true)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                Text(verbatim: text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("No") { onAnswer(false) }.buttonStyle(PillStyle(seed: "No"))
                Button("Go ahead") { onAnswer(true) }.buttonStyle(PillStyle(isProminent: true, seed: "Go ahead"))
            }
        }
        .padding(Self.margin)
        .frame(width: Self.width)
        .font(Theme.bodyFont)
        .foregroundStyle(Theme.ink.ink.color)
        .background { PaperSheet() }
        .environment(\.colorScheme, .light)
    }
}
