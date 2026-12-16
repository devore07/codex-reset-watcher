import SwiftUI

/// A live Claude summary beside the active Codex account, independent of its refresh state.
struct ClaudeDashboardPanel: View {
    @ObservedObject var store: ClaudeUsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
            HStack {
                Label("Claude", systemImage: "chart.bar")
                    .font(CodexStyle.Typography.sectionTitle)
                Spacer()
                Button(store.helperUpdateAvailable ? "Review helper update" : (store.connected ? "Connection settings" : "Connect Claude"))
                {
                    store.showingClaude = true
                }
                .controlSize(.small)
            }
            if store.connected {
                ClaudeUsageRows(store: store, heading: "Current limits", dashboard: true)
                ClaudeResetSection(store: store)
            } else {
                Text(store.emptyMessage)
                    .font(CodexStyle.Typography.body)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .padding(CodexStyle.Spacing.panel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .codexPanel(shadow: false)
            }

            if let error = store.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(CodexStyle.Typography.body)
                    .foregroundStyle(CodexPalette.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { store.reload() }
    }
}
