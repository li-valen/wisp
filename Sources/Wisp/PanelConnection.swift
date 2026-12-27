import AppKit
import SwiftUI
import WispCore

/// Which connection is on, and what it needs.
struct ConnectionSection: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Connection", selection: Binding(get: { state.connection.kind }, set: { state.use($0) })) {
                ForEach(ConnectionKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            switch state.connection.kind {
            case .plan: PlanSection(state: state)
            case .apiKey: KeySection(state: state)
            }
        }
    }
}

private struct PlanSection: View {
    @ObservedObject var state: AppState
    @State private var hasCopied = false

    private static let cost = "Every question counts toward your Claude plan's limits. If you turned on paid extra usage, "
        + "it can still be charged."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch state.connection.plan {
            case nil: Text("Checking whether you are signed in\u{2026}")
            case .ready?: DoneRow(text: "Signed in to your Claude plan")
            case .signedOut?: signIn
            case .missingCLI?: install
            case .unknown(let reason)?:
                Text(reason).fixedSize(horizontal: false, vertical: true)
                checkAgain
            }
            Text(Self.cost).panelCaption()
        }
    }

    @ViewBuilder private var signIn: some View {
        Text("Not signed in to a Claude plan")
        Text("Run this once in Terminal, finish in your browser, then check again. Wisp never sees your sign-in.")
            .panelCaption()
        Text(state.connector.signInCommand)
            .font(.system(size: 11, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.plum.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        HStack(spacing: 8) {
            Button(hasCopied ? "Copied" : "Copy", action: copyCommand)
                .buttonStyle(PillStyle(isProminent: true))
                .accessibilityLabel(hasCopied ? "Copied" : "Copy the sign-in command")
            checkAgain
        }
    }

    @ViewBuilder private var install: some View {
        Text("Claude Code is not installed")
        Text("Your plan works through Claude Code, a command from Anthropic. Install it, then check again.")
            .panelCaption()
        HStack(spacing: 8) {
            LinkPill(title: "Get Claude Code", address: "https://code.claude.com/docs/en/overview", onFailure: state.fail)
            checkAgain
        }
    }

    private var checkAgain: some View {
        Button(state.connection.isCheckingPlan ? "Checking\u{2026}" : "Check again", action: state.connector.checkPlan)
            .buttonStyle(PillStyle())
            .disabled(state.connection.isCheckingPlan)
    }

    private func copyCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        hasCopied = pasteboard.setString(state.connector.signInCommand, forType: .string)
        if !hasCopied { state.fail("The command could not be copied. Select it and press Command+C.") }
    }
}
