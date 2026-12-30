import AppKit
import SwiftUI
import WispHandsCore

/// Asks before a step that sends, deletes for good, pays or hands in personal details. Yes and No are clicks and nothing else: it never
/// takes the keyboard, because the person may be typing somewhere else. Pressing Escape twice stops the task, as always. It comes up on
/// the screen on which the step would happen, and never under the pointer. A click in the first moment is no yes: see `AnswerClick`.
///
/// Only `Senses.live` has it. No test may open it.
@MainActor
final class RiskPanel {
    private let place: WindowPlace
    private var window: RiskWindow?
    private var answer: CheckedContinuation<Bool, Never>?

    /// - Parameter drawings: So that no slip and no board lies over the question.
    init(over drawings: Drawings) { place = WindowPlace(.question, in: drawings) }

    /// False for no, and when the task is stopped meanwhile.
    /// - Parameter showWindow: Brings the window that it is about to the front. The question stays.
    func ask(_ question: RiskQuestion, showWindow: @escaping @MainActor () async -> Void) async -> Bool {
        await ask { self.show(question, showWindow) }
    }

    /// The same for a question about something else than a step.
    func ask(_ words: String) async -> Bool {
        await ask { self.show(RiskQuestionView(text: words) { [weak self] in self?.clicked(isYes: $0) }, at: nil) }
    }

    private func ask(_ show: @MainActor () -> Void) async -> Bool {
        close(with: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                guard !Task.isCancelled else { return answer.resume(returning: false) }
                self.answer = answer
                show()
            }
        } onCancel: {
            Task { @MainActor in self.close(with: false) }
        }
    }

    private func show(_ question: RiskQuestion, _ showWindow: @escaping @MainActor () async -> Void) {
        let onShow: (() -> Void)? = question.isCovered ? { Task { await showWindow() } } : nil
        let place = question.place.map { _ in Self.place(of: question, pointer: NSEvent.mouseLocation, mainHeight: TaskCamera.mainHeight) }
        show(RiskQuestionView(question, onShow: onShow) { [weak self] in self?.clicked(isYes: $0) }, at: place)
    }

    /// - Parameter spot: Where the person looks, if that is known.
    private func show(_ view: RiskQuestionView, at spot: CGPoint?) {
        let window = RiskWindow(view)
        self.window = window
        let pointer = NSEvent.mouseLocation, place = spot ?? pointer
        let screen = NSScreen.screens.first { NSMouseInRect(place, $0.frame, false) } ?? NSScreen.main
        if let screen { window.setFrameOrigin(RiskWindow.origin(for: window.frame.size, in: screen.visibleFrame, awayFrom: pointer, and: spot)) }
        window.orderFrontRegardless()
        self.place.opened(window)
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
        place.closed()
        answer?.resume(returning: isYes)
        answer = nil
    }
}

final class RiskWindow: NSPanel {
    /// How far up it stands, of the room that is left.
    private static let height = 0.7
    /// Between it and the pointer.
    private static let pointerRoom: CGFloat = 24

    private let click = AnswerClick(shownAt: ProcessInfo.processInfo.systemUptime)
    var takesClick: Bool { click.counts(at: ProcessInfo.processInfo.systemUptime) }
    override var canBecomeKey: Bool { false }

    init(_ view: RiskQuestionView) {
        let content = FirstClickHost(rootView: view)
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
        // It may stay for two minutes, and must not cover what they write.
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    /// Its usual place, or the nearest one beside the pointer: a click that is already on its way must not hit it.
    static func origin(for size: CGSize, in area: CGRect, awayFrom pointer: CGPoint) -> CGPoint {
        let usual = CGPoint(x: (area.midX - size.width / 2).rounded(), y: (area.minY + (area.height - size.height) * height).rounded())
        let isFree = { (origin: CGPoint) in
            !CGRect(origin: origin, size: size).insetBy(dx: 1 - pointerRoom, dy: 1 - pointerRoom).contains(pointer)
        }
        guard !isFree(usual) else { return usual }
        let beside = [
            CGPoint(x: pointer.x + pointerRoom, y: usual.y), CGPoint(x: pointer.x - pointerRoom - size.width, y: usual.y),
            CGPoint(x: usual.x, y: pointer.y + pointerRoom), CGPoint(x: usual.x, y: pointer.y - pointerRoom - size.height),
        ]
        let way = { (origin: CGPoint) in abs(origin.x - usual.x) + abs(origin.y - usual.y) }
        return beside.filter { area.contains(CGRect(origin: $0, size: size)) }.min { way($0) < way($1) } ?? usual
    }
}

/// The question on a sheet of the same paper as the panel and the boards.
struct RiskQuestionView: View {
    static let width: CGFloat = 320
    private static let margin: CGFloat = 18

    let text: String
    var command = "", more = 0
    /// Nil if the window that it is about can be seen.
    var onShow: (() -> Void)?
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: MarkColumn.gap) {
                InkDot(color: Theme.apricot).markColumn().accessibilityHidden(true)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                Text(verbatim: text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !command.isEmpty { CommandCard(command: command, more: more) }
            HStack(spacing: 8) {
                if let onShow { Button("Show me", action: onShow).buttonStyle(PillStyle(seed: "Show me")) }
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
