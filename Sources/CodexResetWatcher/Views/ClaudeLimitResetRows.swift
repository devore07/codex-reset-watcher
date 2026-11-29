import SwiftUI

/// Read-only: resets are used in Claude under Settings > Usage, never from the watcher.
struct ClaudeLimitResetRows: View {
    @ObservedObject var store: ClaudeUsageStore
    /// The Detailed menu has no spare height, so it shows one line.
    var summaryOnly = false
    private static let limit = 3

    var body: some View {
        if store.desktopEnabled, store.report != nil {
            let resets = store.availableLimitResets
            VStack(alignment: .leading, spacing: CodexStyle.Spacing.tight) {
                Text(title(resets)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                ForEach(Array((resets ?? []).prefix(summaryOnly ? 0 : Self.limit).enumerated()), id: \.offset) { _, reset in
                    HStack {
                        Text("\(reset.kind.rawValue) reset\(reset.count > 1 ? " ×\(reset.count)" : "") expires")
                        Spacer(minLength: CodexStyle.Spacing.tight)
                        Text(reset.expiresAt.map { DateFormatting.weekdayCompact($0) } ?? "Expiry unavailable").monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                if !summaryOnly, let resets, resets.count > Self.limit { Text("More in Claude Settings > Usage") }
            }
            .font(CodexStyle.Typography.caption)
            .foregroundStyle(CodexPalette.secondaryText)
        }
    }

    private func title(_ resets: [ClaudeLimitReset]?) -> String {
        guard let resets else { return "Claude limit resets unavailable" }
        let total = "Claude limit resets: \(resets.reduce(0) { $0 + $1.count })"
        guard summaryOnly, let next = resets.first?.expiresAt else { return total }
        return "\(total) · next expires \(DateFormatting.weekdayCompact(next))"
    }
}
