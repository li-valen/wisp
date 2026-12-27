import AppKit
import Combine
import SwiftUI
import WispCanvas

/// A line to type in, in an inked box that turns coral while it takes typing.
///
/// SwiftUI draws the hint of its own field in the system's grey, which is too faint to read on paper, and ignores a color
/// for it. This is the AppKit field that SwiftUI uses underneath, with the hint in the theme's soft ink.
struct InkTextField: View {
    /// What to type. VoiceOver reads it as the name of the field.
    let hint: String
    @Binding var text: String
    /// Shows dots instead of the text.
    var isSecret = false
    /// Gives each box its own line.
    let seed: String
    /// Goes up when the cursor is wanted here.
    var calls = 0
    let onSubmit: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isFocused = false

    var body: some View {
        FieldBridge(
            look: FieldBox.Look(hint: hint, isEnabled: isEnabled, calls: calls), isSecret: isSecret, text: $text, isFocused: $isFocused, onSubmit: onSubmit
        )
        .background { FieldFace(isFocused: isFocused, isEnabled: isEnabled, seed: seed) }
    }
}

/// The box of a text field.
struct FieldFace: View {
    var isFocused = false
    var isEnabled = true
    let seed: String

    private static let radius: CGFloat = 8

    var body: some View {
        ZStack {
            if isEnabled { InkPatch(radius: Self.radius).fill(Theme.ink.card.color).offset(x: 0.8, y: 1.1) }
            if isFocused { InkFrame(radius: Self.radius, pen: Pen(weight: 4.6), seed: seed).fill(Theme.ink.accent.opacity(0.5).color) }
            InkFrame(radius: Self.radius, pen: Pen(weight: 1.3), seed: seed).fill(line.color)
        }
    }

    private var line: InkColor {
        if !isEnabled { return Theme.ink.softInk.opacity(0.7) }
        return isFocused ? Theme.ink.coral.ink : Theme.ink.ink
    }
}

// MARK: - AppKit

private struct FieldBridge: NSViewRepresentable {
    private static let leastWidth: CGFloat = 60

    let look: FieldBox.Look
    let isSecret: Bool
    @Binding var text: String
    @Binding var isFocused: Bool
    let onSubmit: () -> Void

    func makeNSView(context: Context) -> FieldBox { FieldBox(isSecret: isSecret) }

    func updateNSView(_ box: FieldBox, context: Context) {
        box.onChange = { text = $0 }
        box.onFocusChange = { isFocused = $0 }
        box.onSubmit = onSubmit
        box.show(text, look: look)
    }

    /// As wide as it may be, and one line high.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView box: FieldBox, context: Context) -> CGSize? {
        CGSize(width: max(proposal.width ?? Self.leastWidth, Self.leastWidth), height: box.fittingSize.height)
    }
}

/// The text field with room around it. A click on that room also starts typing.
final class FieldBox: NSView, NSTextFieldDelegate {
    struct Look: Equatable {
        let hint: String
        let isEnabled: Bool
        var calls = 0
    }

    private static let padding = CGSize(width: 9, height: 6)

    var onChange: ((String) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    var onSubmit: (() -> Void)?

    private let field: NSTextField
    private var look: Look?
    private var isFocused = false
    /// The cursor was called, and is not here yet.
    private var isCalled = false
    private var focusWatch: NSKeyValueObservation?
    private var undoWatch: AnyCancellable?

    init(isSecret: Bool) {
        field = isSecret ? NSSecureTextField() : NSTextField()
        super.init(frame: .zero)
        field.delegate = self
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: Theme.bodySize)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding.width),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding.width),
            field.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding.height),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding.height),
        ])
        // The editor of a field takes typing back without telling the field.
        let center = NotificationCenter.default
        undoWatch = center.publisher(for: .NSUndoManagerDidUndoChange).merge(with: center.publisher(for: .NSUndoManagerDidRedoChange))
            .sink { [weak self] change in self?.typingWasUndone(by: change.object as? UndoManager) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("FieldBox is only made in code") }

    func show(_ text: String, look: Look) {
        // AppKit does not report what an input method is still composing, so until that is done the field knows better.
        if editor?.hasMarkedText() != true, field.stringValue != text { field.stringValue = text }
        guard look != self.look else { return }
        let isCalledNow = look.calls != self.look?.calls ?? 0
        isCalled = isCalled || isCalledNow
        self.look = look
        field.isEnabled = look.isEnabled
        field.textColor = NSColor(Theme.ink.ink.color)
        field.placeholderAttributedString = NSAttributedString(string: look.hint, attributes: [
            .foregroundColor: NSColor(Theme.ink.softInk.color), .font: NSFont.systemFont(ofSize: Theme.bodySize),
        ])
        field.setAccessibilityLabel(look.hint)
        if isCalledNow || isCursorFree { takeCursor() }
    }

    // MARK: Focus

    override func mouseDown(with event: NSEvent) {
        if field.isEnabled { window?.makeFirstResponder(field) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusWatch = window?.observe(\.firstResponder) { [weak self] _, _ in
            // The field gets its editor a moment after it becomes the first responder.
            DispatchQueue.main.async { self?.reportFocus() }
        }
        takeCursor()
    }

    /// Nobody types in another field or records a shortcut. A call that had to wait does not interrupt that.
    private var isCursorFree: Bool { window?.firstResponder === window }

    /// Comes when it was called and something can be typed here. Typing goes on at the end of what is there, and a cursor that is here
    /// already stays where it is.
    private func takeCursor() {
        guard isCalled, field.isEnabled, let window else { return }
        isCalled = false
        guard editor == nil, window.makeFirstResponder(field) else { return }
        editor?.moveToEndOfDocument(nil)
    }

    private var editor: NSTextView? { field.currentEditor() as? NSTextView }

    private func reportFocus() {
        if isCursorFree { takeCursor() }
        let editor = editor
        editor?.insertionPointColor = NSColor(Theme.coral)
        guard isFocused != (editor != nil) else { return }
        isFocused = editor != nil
        onFocusChange?(isFocused)
    }

    // MARK: Typing

    func controlTextDidChange(_ notification: Notification) { reportText() }

    private func reportText() { onChange?(field.stringValue) }

    private func typingWasUndone(by manager: UndoManager?) {
        guard let editor, let manager, editor.undoManager === manager, !editor.hasMarkedText() else { return }
        reportText()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
        reportText()  // only what can be seen is ever sent
        onSubmit?()
        return true
    }
}
