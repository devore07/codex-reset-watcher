import SwiftUI

struct AccountDetailView: View {
    let detail: AccountDetailState
    @ObservedObject var claudeStore: ClaudeUsageStore
    let cachedAccountCount: Int
    @Binding var appearanceModeRawValue: String
    let onRefresh: () -> Void
    let onForget: (AccountSnapshotID) -> Void
    let onClearStale: () -> Void
    let onClearCached: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopSection) {
            headerCard

            if detail.isCached {
                snapshotBanner
            }

            ScrollView {
                if detail.isActive {
                    HStack(alignment: .top, spacing: CodexStyle.Spacing.section) {
                        codexColumn
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        ClaudeDashboardPanel(store: claudeStore)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .padding(.vertical, 2)
                } else {
                    codexColumn
                        .padding(.vertical, 2)
                }
            }

            footer
        }
        .padding(CodexStyle.Spacing.desktopPage)
    }

    private var codexColumn: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
            if detail.isActive {
                HStack {
                    Label("Codex", systemImage: "terminal")
                        .font(CodexStyle.Typography.sectionTitle)
                    Spacer()
                    if detail.isBlocked {
                        CodexStatusBadge(text: usageOld ? "Previously blocked" : "Blocked", tone: .danger, filled: true)
                    }
                }
            }
            if detail.liveState == .signedOut {
                VStack(alignment: .leading, spacing: CodexStyle.Spacing.stack) {
                    Text(detail.errorMessages.first ?? "Open Codex Desktop and sign in first.")
                    Button("Refresh after signing in", action: onRefresh)
                        .disabled(detail.isRefreshing)
                }
                .font(CodexStyle.Typography.body)
                .padding(CodexStyle.Spacing.panel)
                .frame(maxWidth: .infinity, alignment: .leading)
                .codexPanel(shadow: false)
            } else if detail.liveState == .loading {
                loadingState.padding(CodexStyle.Spacing.panel)
            } else {
                ForEach(detail.errorMessages, id: \.self) { message in
                    errorBanner(message)
                }
                if !detail.usageWindows.isEmpty {
                    usageSection
                }
                resetSection
                if detail.nudge.tier != .noResets || detail.usageWindows.contains(where: { $0.kind == .fiveHour }) {
                    NudgeCardView(nudge: detail.nudge)
                }
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 10) {
            CodexArtworkThumbnail()
                .frame(width: CodexStyle.Size.compactArtworkWidth, height: CodexStyle.Size.compactArtworkHeight)

            VStack(alignment: .leading, spacing: CodexStyle.Spacing.tight) {
                Text(detail.liveState == .signedOut ? "Codex signed out" : detail.accountLabel)
                    .font(CodexStyle.Typography.sectionTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if detail.liveState != .signedOut {
                    Text(detail.liveState == .live ? detail.planLabel : "\(detail.planLabel) · \(detail.statusDetail)")
                        .font(CodexStyle.Typography.caption)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()

            if let count = detail.resetCountState.count {
                let noun = count == 1 ? "reset" : "resets"
                Text("\(count) Codex \(noun) \(detail.isCached ? "last seen" : "available")")
                    .font(CodexStyle.Typography.cardTitle)
                    .monospacedDigit()
                    .fixedSize()
            }
        }
        .padding(CodexStyle.Spacing.densePanel)
        .codexPanel(shadow: false)
    }

    private var snapshotBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            CodexIconBadge(
                systemName: detail.isStale ? "clock.badge.exclamationmark" : "clock.arrow.circlepath",
                tone: detail.isStale ? .warning : .neutral,
                size: CodexStyle.Size.iconBadge,
                symbolSize: CodexStyle.Icon.content
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(detail.statusTitle)
                    .font(CodexStyle.Typography.cardTitle)
                Text(
                    detail.isStale
                        ? "This saved reset time has passed. Refresh checks the account currently signed in to Codex."
                        : "This saved snapshot does not update live. Refresh checks the account currently signed in to Codex."
                )
                .font(.subheadline)
                .foregroundStyle(CodexPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(CodexStyle.Spacing.panel)
        .codexPanel(
            background: detail.isStale ? CodexTone.warning.background : CodexTone.neutral.background,
            border: detail.isStale ? CodexTone.warning.border : CodexTone.neutral.border,
            shadow: false
        )
    }

    private var usageOld: Bool { detail.isUsageOld(at: claudeStore.now) }

    private var usageSection: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
            CodexSectionHeader(
                title: detail.isCached ? "Saved limits" : "Current limits",
                detail: detail.isCached ? "Last saved values" : DateFormatting.usageUpdated(detail.usageCapturedAt, old: usageOld))
            ForEach(detail.usageWindows) { window in
                let expired = window.window.hasExpired(at: claudeStore.now)
                let remaining = expired ? nil : window.remainingPercent
                let muted = expired || usageOld || detail.isCached
                DashboardUsageRow(
                    title: window.title, remaining: remaining, reset: window.window.resetDate,
                    seconds: window.window.resetAfterSeconds, now: claudeStore.now,
                    status: usageStatus(window, expired: expired),
                    tone: muted ? .muted : (detail.isBlocked ? .danger : .usage(remainingPercent: remaining)))
            }
        }
    }

    private func usageStatus(_ window: UsageLimitDisplay, expired: Bool) -> String? {
        if expired { return detail.isCached ? "Saved reset has passed" : "Awaiting updated usage" }
        if usageOld { return "Last known usage" }
        if window.limitReached { return detail.isCached ? "Limit reached when saved" : "Limit reached" }
        if window.remainingPercent == nil { return "Usage unavailable" }
        return nil
    }

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
            CodexSectionHeader(
                title: "Reset credits",
                detail: resetSectionDetail
            )

            if detail.totalResetCount == 0 {
                emptyState
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(detail.resetRows()) { row in
                        if let credit = row.credit {
                            CreditRowView(credit: credit, ordinal: row.ordinal)
                        } else {
                            MissingResetExpiryRowView(ordinal: row.ordinal)
                        }
                    }
                }
            }
        }
    }

    private var resetSectionDetail: String {
        switch detail.resetCountState {
        case .loading:
            return "Checking availability"
        case .unavailable:
            return "Count unavailable"
        case .known(let count):
            return "\(count) \(detail.isCached ? "last seen" : "available")"
        }
    }

    private var loadingState: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.large)
            Text("Checking Codex usage...")
                .font(CodexStyle.Typography.sectionTitle)
            Text("Loading current limits and reset credits.")
                .font(.body)
                .foregroundStyle(CodexPalette.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Label(footerStatus, systemImage: detail.isCached ? "clock.arrow.circlepath" : "clock")
                .font(.subheadline)
                .foregroundStyle(CodexPalette.secondaryText)

            Spacer()

            CodexSegmentedPicker("Appearance", selection: appearanceModeSelection) {
                ForEach(CodexAppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .frame(width: 184)

            if hasSnapshotActions {
                Menu {
                    if detail.canForget, let snapshotID = detail.snapshotID {
                        Button {
                            onForget(snapshotID)
                        } label: {
                            Label(detail.isStale ? "Forget stale" : "Forget this snapshot", systemImage: "trash")
                        }
                    }

                    if detail.staleSnapshotCount > 0 {
                        Button {
                            onClearStale()
                        } label: {
                            Label("Clear stale snapshots", systemImage: "clock.badge.exclamationmark")
                        }
                    }

                    if cachedAccountCount > 0 {
                        Button {
                            onClearCached()
                        } label: {
                            Label("Clear all cached snapshots", systemImage: "xmark.circle")
                        }
                    }
                } label: {
                    Label("Snapshots", systemImage: "archivebox")
                }
            }

            Button {
                onRefresh()
            } label: {
                Label(detail.isRefreshing ? "Refreshing" : detail.refreshActionTitle, systemImage: "arrow.clockwise")
            }
            .disabled(!detail.canRefresh || detail.isRefreshing)
        }
        .controlSize(.small)
    }

    private var footerStatus: String {
        if detail.isCached {
            return "Cached snapshot"
        }
        return "Codex checks every 5 min · Claude follows its source"
    }

    private var hasSnapshotActions: Bool {
        detail.canForget || detail.staleSnapshotCount > 0 || cachedAccountCount > 0
    }

    private var appearanceModeSelection: Binding<String> {
        Binding {
            CodexAppearanceMode(rawValue: appearanceModeRawValue)?.rawValue ?? CodexAppearanceMode.auto.rawValue
        } set: { newValue in
            appearanceModeRawValue = CodexAppearanceMode(rawValue: newValue)?.rawValue ?? CodexAppearanceMode.auto.rawValue
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: detail.resetCountState.isKnown ? "checkmark.seal" : "calendar.badge.questionmark")
                .font(.system(size: 30))
                .foregroundStyle(CodexPalette.secondaryText)
                .accessibilityHidden(true)
            Text(emptyStateTitle)
                .font(CodexStyle.Typography.sectionTitle)
            Text(emptyStateDetail)
                .font(.body)
                .foregroundStyle(CodexPalette.secondaryText)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .codexPanel(shadow: false)
    }

    private var emptyStateTitle: String {
        if detail.isCached {
            return "No reset-credit dates saved."
        }
        if detail.resetCountState == .loading {
            return "Checking reset credits..."
        }
        if detail.resetCountState == .unavailable {
            return "Reset-credit details are unavailable."
        }
        return "No reset credits available."
    }

    private var emptyStateDetail: String {
        if detail.isCached {
            return "This snapshot did not include expiry dates for its reset credits."
        }
        if !detail.resetCountState.isKnown {
            return "Refresh to check for reset credits."
        }
        return "New credits will appear here when Codex reports them."
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(CodexPalette.warningOrange)
                .accessibilityHidden(true)
            Text(message)
                .font(.body)
                .foregroundStyle(CodexPalette.primaryText)
                .lineLimit(3)
        }
        .padding(CodexStyle.Spacing.rowVertical)
        .frame(maxWidth: .infinity, alignment: .leading)
        .codexPanel(
            background: CodexTone.warning.background,
            border: CodexTone.warning.border,
            shadow: false
        )
    }
}

struct NudgeCardView: View {
    let nudge: UsageNudge

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CodexIconBadge(
                systemName: iconName,
                tone: nudge.tone,
                size: CodexStyle.Size.smallIconBadge,
                symbolSize: CodexStyle.Icon.badge
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(nudge.title)
                        .font(CodexStyle.Typography.cardTitle)
                    Spacer()
                    Text(nudge.detail)
                        .font(CodexStyle.Typography.caption)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                }

                Text(nudge.message)
                    .font(CodexStyle.Typography.body)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(CodexStyle.Spacing.densePanel)
        .codexPanel(background: nudge.tone.background, border: nudge.tone.border, shadow: false)
    }

    private var iconName: String {
        switch nudge.tier {
        case .spend:
            return "bolt.fill"
        case .blocked:
            return "exclamationmark.octagon.fill"
        case .expiringReset:
            return "exclamationmark.octagon.fill"
        case .deadline:
            return "bolt.badge.clock"
        case .useIfBlocked:
            return "bolt.badge.clock"
        case .waitFiveHour:
            return "hourglass"
        case .hold:
            return "shield.fill"
        case .steady:
            return "gauge"
        case .noResets:
            return "exclamationmark.triangle.fill"
        case .unavailable:
            return "questionmark.circle"
        }
    }
}

extension UsageNudge {
    var tone: CodexTone {
        switch tier {
        case .spend:
            return .success
        case .blocked, .expiringReset:
            return .danger
        case .deadline:
            return .warning
        case .useIfBlocked:
            return .warning
        case .waitFiveHour, .hold, .steady:
            return .neutral
        case .noResets, .unavailable:
            return .muted
        }
    }
}
