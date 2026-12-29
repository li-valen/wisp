import AppKit
import SwiftUI
import WispCanvas
import WispCore

/// Which connection is on, and what it needs.
struct ConnectionSection: View {
    @ObservedObject var state: AppState
    /// Whether this is what the user should do next.
    let isNext: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.connection.offersPlan {
                InkSegments(
                    title: "Connection", choices: ConnectionKind.allCases.map { ($0, $0.title) },
                    selection: Binding(get: { state.connection.kind }, set: { state.use($0) })
                )
            }
            switch state.connection.kind {
            case .plan: PlanSection(state: state, isNext: isNext)
            case .apiKey: KeySection(state: state, isNext: isNext)
            }
        }
    }
}

// MARK: - Where it stands

/// The setup. It is above everything else while something of it is missing or broken, and otherwise folded away under More.
struct SetupSections: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: Permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PermissionsSection(permissions: permissions, isShortcutBroken: state.shortcut == .notAllowed, next: state.nextStep)
            PanelDivider(seed: "permissions")
            ConnectionSection(state: state, isNext: state.nextStep == .connect)
        }
    }
}

/// The same under More, once it is done.
struct ConnectionRow: View {
    @ObservedObject var state: AppState
    @Binding var isOpen: Bool

    var body: some View {
        FoldRow(title: "Connection", note: state.connection.kind.title, isOpen: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                ConnectionSection(state: state, isNext: state.nextStep == .connect)
                PermissionsSection(permissions: state.permissions, isShortcutBroken: state.shortcut == .notAllowed, next: state.nextStep)
            }
        }
    }
}

// MARK: - The plan

private struct PlanSection: View {
    @ObservedObject var state: AppState
    let isNext: Bool
    @State private var hasCopied = false

    private static let cost = "Counts toward your Claude plan's limits. Paid extra usage can still be charged."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch state.connection.plan {
            case nil: Text("Checking whether you are signed in\u{2026}")
            case .ready?: MarkRow(text: "Signed in to your Claude plan")
            case .signedOut?: signIn
            case .missingCLI?: install
            case .unknown(let reason)?:
                Text(reason).fixedSize(horizontal: false, vertical: true)
                checkAgain()
            }
            Text(Self.cost).panelCaption()
        }
    }

    @ViewBuilder private var signIn: some View {
        Text("Not signed in to a Claude plan")
        Text("Run this once in Terminal and finish in your browser. Wisp never sees your sign-in.")
            .panelCaption()
        Text(state.connector.signInCommand)
            .font(.system(size: 11, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                InkPatch(radius: 8).fill(Theme.ink.card.color)
                InkFrame(radius: 8, pen: Pen(weight: 1, entry: 0.4, exit: 0.3), seed: "command").fill(Theme.ink.softInk.color)
            }
        HStack(spacing: 8) {
            Button(hasCopied ? "Copied" : "Copy", action: copyCommand)
                .buttonStyle(PillStyle(isProminent: isNext && !hasCopied, seed: "Copy"))
                .accessibilityLabel(hasCopied ? "Copied" : "Copy the sign-in command")
            checkAgain(isProminent: isNext && hasCopied)
        }
    }

    @ViewBuilder private var install: some View {
        Text("Claude Code is not installed")
        Text("Your plan works through this command from Anthropic. Install it, then check again.")
            .panelCaption()
        HStack(spacing: 8) {
            LinkPill(
                title: "Get Claude Code", address: "https://code.claude.com/docs/en/overview", isProminent: isNext, onFailure: state.fail
            )
            checkAgain()
        }
    }

    private func checkAgain(isProminent: Bool = false) -> some View {
        Button(state.connection.isCheckingPlan ? "Checking\u{2026}" : "Check again", action: state.connector.checkPlan)
            .buttonStyle(PillStyle(isProminent: isProminent, seed: "Check"))
            .disabled(state.connection.isCheckingPlan)
    }

    private func copyCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        hasCopied = pasteboard.setString(state.connector.signInCommand, forType: .string)
        if !hasCopied { state.fail("The command could not be copied. Select it and press Command+C.") }
    }
}
