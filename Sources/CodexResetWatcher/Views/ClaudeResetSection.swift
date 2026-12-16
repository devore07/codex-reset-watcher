import SwiftUI

/// Dashboard reset cards and advice, matching Codex. Read-only: resets are used in Claude, never from the watcher.
struct ClaudeResetSection: View {
    @ObservedObject var store: ClaudeUsageStore

    var body: some View {
        if store.showsLimitResets {
            VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
                CodexSectionHeader(
                    title: "Limit resets",
                    detail: [store.limitResetCheckedLabel, store.limitResetCountLabel].compactMap { $0 }.joined(separator: " · "))
                VStack(spacing: 6) {
                    ForEach(Array(store.limitResetCards.enumerated()), id: \.element.id) { index, card in
                        CreditRowView(credit: card, ordinal: index + 1)
                    }
                }
                if let nudge = store.nudge { NudgeCardView(nudge: nudge) }
            }
        }
    }
}
