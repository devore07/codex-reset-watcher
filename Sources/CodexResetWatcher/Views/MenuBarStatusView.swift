import AppKit
import SwiftUI

extension AccountDetailState {
    func codexMenuTitle(at now: Date) -> String {
        guard isBlocked else { return "Codex" }
        return isUsageOld(at: now) ? "Codex was blocked" : "Codex blocked"
    }
}

struct MenuBarStatusView: View {

    @ObservedObject var store: ResetCreditsStore
    @ObservedObject var claudeStore: ClaudeUsageStore
    @ObservedObject var mainWindowController: MainWindowController
    @Binding var appearanceModeRawValue: String
    @Binding var menuViewModeRawValue: String
    @AppStorage(MenuBarProvider.key) private var provider = MenuBarProvider.alternate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    // A status item can open on a different display from the dashboard.
    var screenHeight = NSScreen.screens.map(\.visibleFrame.height).min() ?? 700

    // Leave room for failed checks and the footer without forcing a viewport.
    private var shortDisplay: Bool { screenHeight < 750 }

    private var resetLimit: Int {
        if isCompact { return screenHeight < 700 ? 2 : ResetRow.menuLimit }
        if screenHeight < 640 { return 0 }
        if screenHeight < 800 { return 1 }
        if screenHeight < 1_000 { return 2 }
        return ResetRow.menuLimit
    }

    private var appearanceModeSelection: Binding<String> {
        Binding {
            CodexAppearanceMode(rawValue: appearanceModeRawValue)?.rawValue ?? CodexAppearanceMode.auto.rawValue
        } set: { newValue in
            appearanceModeRawValue = CodexAppearanceMode(rawValue: newValue)?.rawValue ?? CodexAppearanceMode.auto.rawValue
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Usage limits").font(CodexStyle.Typography.menuTitle)
                Spacer()
                CodexSegmentedPicker("Menu view", selection: $menuViewModeRawValue) {
                    ForEach(MenuViewMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .frame(width: 190)
            }

            if !isCompact {
                HStack(spacing: CodexStyle.Spacing.rowGap) {
                    if provider.includesCodex { header }
                    Spacer()
                    Text(MenuBarSection.displaySettings.rawValue).font(CodexStyle.Typography.menuRowMeta)
                    appearancePicker
                }
            }

            Divider()

            Group {
                if isCompact {
                    CompactUsageSummary(
                        detail: detail, claudeStore: claudeStore,
                        resetLimit: resetLimit, onShowAllResets: showDashboard, onShowClaude: showClaudeDetails)
                } else {
                    dynamicContent
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Divider()

            footer
        }
        .padding(CodexStyle.Spacing.menuPadding)
        .frame(
            width: isCompact
                ? CodexStyle.Size.compactMenuWidth
                : (showsBoth ? CodexStyle.Size.multiProviderMenuWidth : CodexStyle.Size.menuWidth)
        )
        .background(reduceTransparency || contrast == .increased ? CodexPalette.menuPopoverBackground : .clear)
        .codexButtonStyle()
    }

    private var showsBoth: Bool { provider == .alternate && claudeStore.connected }

    private var isCompact: Bool {
        (MenuViewMode(rawValue: menuViewModeRawValue) ?? .compact) == .compact
    }

    private var dynamicContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            if provider.includesCodex, store.liveState != .signedOut, !store.errorMessages.isEmpty {
                errorRow(store.errorMessages.joined(separator: " "))
            }

            currentLimitsSection
            if showCodexResetsSection || (provider.includesClaude && claudeStore.showsLimitResets) {
                resetRows

                Divider()

                HStack(alignment: .top, spacing: CodexStyle.Spacing.section) {
                    if showCodexResetsSection {
                        advice("Codex", nudge: store.nudge, symbol: store.statusSymbolName, action: showDashboard)
                    }
                    if provider.includesClaude, let claudeNudge = claudeStore.nudge {
                        advice("Claude", nudge: claudeNudge, symbol: claudeNudge.symbolName, action: showClaudeDetails)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if isCompact { appearancePicker }
            Button {
                claudeStore.requestRefresh()
                Task {
                    await store.refresh()
                }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(store.isRefreshing)

            Spacer()

            SettingsLink {
                Image(systemName: "gearshape")
            }
            .help("Settings")
            .accessibilityLabel("Settings")

            Button("Open") {
                showMainWindow()
            }

            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .controlSize(.small)
    }

    private var showCodexResetsSection: Bool { provider.includesCodex && store.liveState != .signedOut }

    private var currentLimitsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            menuSectionHeader(MenuBarSection.currentLimits.rawValue)
            if showsBoth {
                HStack(alignment: .top, spacing: CodexStyle.Spacing.section) {
                    codexLimitsGroup.frame(maxWidth: .infinity, alignment: .topLeading)
                    claudeLimitsGroup.frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                if provider.includesCodex { codexLimitsGroup }
                if provider.includesClaude { claudeLimitsGroup }
            }
        }
    }

    private var codexLimitsGroup: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(detail.codexMenuTitle(at: claudeStore.now))
                    .font(CodexStyle.Typography.menuRowTitle)
                    .foregroundStyle(detail.isBlocked ? CodexPalette.urgentText : CodexPalette.primaryText)
                Spacer()
                if detail.liveState != .signedOut {
                    Text(currentLimitsDetail).font(CodexStyle.Typography.menuRowMeta)
                        .foregroundStyle(CodexPalette.secondaryText)
                }
            }

            if detail.usageWindows.isEmpty {
                emptyLimitsRow
            } else {
                ForEach(detail.usageWindows) { window in
                    limitRow(window)
                }
            }
        }
    }

    private var claudeLimitsGroup: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.tight) {
            if claudeStore.connected {
                ClaudeUsageRows(store: claudeStore, openDetails: showClaudeDetails, summarizeFable: screenHeight < 880)
            }
            if claudeStore.report == nil {
                Button(claudeStore.connected ? "Claude details" : "Connect Claude", action: showClaudeDetails)
                    .font(CodexStyle.Typography.menuRowMeta)
            }
        }
    }

    private var header: some View {
        HStack(spacing: CodexStyle.Spacing.rowGap) {
            if showsBoth {
                CodexArtworkThumbnail(compact: true)
                    .frame(width: CodexStyle.Size.menuArtworkWidth, height: CodexStyle.Size.menuArtworkHeight)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(store.accountDisplayLabel)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .lineLimit(1).truncationMode(.middle)
                if let capturedAt = store.usageCapturedAt {
                    Text(showsBoth ? "Updated \(DateFormatting.weekdayCompact(capturedAt))" : DateFormatting.compact(capturedAt))
                        .font(CodexStyle.Typography.menuRowMeta)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                        .help(DateFormatting.usageUpdated(capturedAt, old: detail.isUsageOld(at: claudeStore.now)))
                }
            }
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var appearancePicker: some View {
        CodexSegmentedPicker("Appearance", selection: appearanceModeSelection) {
            ForEach(CodexAppearanceMode.allCases) { mode in
                Text(mode.title).tag(mode.rawValue)
            }
        }
        .frame(width: CodexStyle.Size.menuControlWidth)
    }

    private func limitRow(_ window: UsageLimitDisplay) -> some View {
        let expired = window.window.hasExpired(at: claudeStore.now)
        let old = detail.isUsageOld(at: claudeStore.now)
        let remaining = expired ? nil : window.remainingPercent
        let blocked = window.limitReached && !expired && !old
        let tone: CodexTone = expired || old ? .muted : (detail.isBlocked ? .danger : .usage(remainingPercent: remaining))
        return HStack(alignment: .center, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(
                systemName: window.kind == .weekly ? "calendar" : "clock",
                tone: tone,
                size: 24,
                symbolSize: CodexStyle.Icon.menu
            )
            .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 4) {
                Text(window.title)
                    .font(CodexStyle.Typography.menuRowTitle)
                    .lineLimit(1)
                Text(expired ? "Awaiting updated usage" : resetText(window))
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                LimitMeterView(
                    label: "\(window.title) remaining",
                    remainingPercent: remaining,
                    tone: tone,
                    height: CodexStyle.Meter.menuHeight
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Text(expired ? "Updating" : blocked ? "Blocked" : remainingText(remaining))
                .font(CodexStyle.Typography.menuMetric)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: CodexStyle.Size.menuMetricColumn, alignment: .trailing)
        }
        .codexRow(isSelected: window.kind == .weekly, minHeight: 56)
    }

    private var resetRows: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !showCodexResetsSection {
                menuSectionHeader(
                    MenuBarSection.bankedResetsExpiration.rawValue, detail: "Claude · \(claudeStore.limitResetCountLabel)")
                claudeResetRows
            } else if provider == .alternate, claudeStore.showsLimitResets {
                menuSectionHeader(MenuBarSection.bankedResetsExpiration.rawValue)
                HStack(alignment: .top, spacing: CodexStyle.Spacing.section) {
                    VStack(alignment: .leading, spacing: 7) {
                        menuSectionHeader("Codex", detail: resetCountDetail)
                        codexResetRows(columns: 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 7) {
                        menuSectionHeader("Claude", detail: claudeStore.limitResetCountLabel)
                        claudeResetRows
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                menuSectionHeader(MenuBarSection.bankedResetsExpiration.rawValue, detail: "Codex · \(resetCountDetail)")
                codexResetRows(columns: showsBoth ? 2 : 1)
            }
        }
    }

    @ViewBuilder
    private func codexResetRows(columns: Int) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: CodexStyle.Spacing.section), count: columns),
            spacing: 7
        ) {
            ForEach(detail.resetRows(limit: resetLimit)) { row in
                if let credit = row.credit {
                    resetExpiryRow(title: "Reset \(row.ordinal)", credit: credit)
                } else {
                    missingResetExpiryRow(ordinal: row.ordinal)
                }
            }
        }

        if detail.totalResetCount > resetLimit {
            Button("Show all reset expirations", action: showDashboard)
                .font(CodexStyle.Typography.menuRowMeta)
                .accessibilityLabel("Show all Codex reset expirations")
        }

        if detail.totalResetCount == 0, store.creditsErrorMessage == nil {
            emptyResetRow
        }
    }

    @ViewBuilder
    private var claudeResetRows: some View {
        let cards = claudeStore.limitResetCards
        ForEach(cards.prefix(resetLimit)) { card in
            resetExpiryRow(title: card.title ?? "Reset", credit: card)
        }
        HStack {
            if let label = claudeStore.limitResetCheckedLabel {
                Text(label).foregroundStyle(CodexPalette.secondaryText)
            }
            if cards.count > resetLimit {
                Spacer()
                Button("Show all resets", action: showClaudeDetails)
                    .accessibilityLabel("Show all Claude reset expirations")
            }
        }
        .font(CodexStyle.Typography.menuRowMeta)
    }

    private func resetExpiryRow(title: String, credit: ResetCreditDisplay) -> some View {
        let urgency = ResetExpiryUrgency.make(expiresAt: credit.expiresAt, isAvailable: credit.isAvailable)
        let tone = CodexTone.resetUrgency(urgency)

        return HStack(alignment: .center, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: resetIconName(for: urgency), tone: tone, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) expires:")
                    .font(CodexStyle.Typography.menuRowTitle)
                    .lineLimit(1)

                if let status = urgency.visibleExpiryStatus {
                    Text(status)
                        .font(CodexStyle.Typography.menuRowMeta)
                        .fontWeight(.semibold)
                        .foregroundStyle(tone.foreground)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 0) {
                Text(DateFormatting.weekdayDate(credit.expiresAt))
                Text(DateFormatting.timeOnly(credit.expiresAt))
            }
            .font(CodexStyle.Typography.menuDate)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(width: CodexStyle.Size.menuDateColumn, alignment: .trailing)
        }
        .codexRow(minHeight: urgency.visibleExpiryStatus == nil ? 52 : 58)
    }

    private func missingResetExpiryRow(ordinal: Int) -> some View {
        HStack(alignment: .center, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: "calendar.badge.questionmark", tone: .muted, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            Text("Reset \(ordinal) expires:")
                .font(CodexStyle.Typography.menuRowTitle)
                .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 0) {
                Text("Expiry")
                Text("unavailable")
            }
            .font(CodexStyle.Typography.menuDate)
            .multilineTextAlignment(.trailing)
            .frame(width: CodexStyle.Size.menuDateColumn, alignment: .trailing)
        }
        .codexRow(minHeight: 52)
    }

    private var detail: AccountDetailState {
        store.detail(for: .active)
    }

    private func menuSectionHeader(_ title: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(CodexStyle.Typography.menuRowMeta.weight(.semibold))
                .foregroundStyle(CodexPalette.secondaryText)

            Spacer()

            if let detail {
                Text(detail)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
    }

    private var emptyLimitsRow: some View {
        HStack(alignment: .top, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: "gauge.with.dots.needle.0percent", tone: .muted, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 2) {
                Text(emptyLimitsTitle)
                    .font(CodexStyle.Typography.menuRowTitle)
                    .foregroundStyle(CodexPalette.primaryText)
                    .lineLimit(1)

                Text(emptyLimitsDetail)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(2)
            }

            Spacer()
        }
        .codexRow(minHeight: 50)
    }

    private var emptyLimitsTitle: String {
        switch store.liveState {
        case .loading:
            return "Checking current limits"
        case .signedOut:
            return "Sign in to Codex Desktop"
        case .partial, .failed:
            return "Current limits unavailable"
        case .live, .cached:
            return "No current limits shown"
        }
    }

    private var emptyLimitsDetail: String {
        switch store.liveState {
        case .loading:
            return "Waiting for Codex to respond."
        case .signedOut:
            return "Refresh here after signing in."
        case .partial, .failed:
            return "Refresh to try the live check again."
        case .live, .cached:
            return "Codex did not return a usable limit."
        }
    }

    private var currentLimitsDetail: String {
        if store.usage != nil, detail.isUsageOld(at: claudeStore.now) {
            return "Last known"
        }
        if detail.usageWindows.contains(where: { $0.window.hasExpired(at: claudeStore.now) }) {
            return "Updating"
        }
        switch store.liveState {
        case .loading:
            return "Checking"
        case .live:
            return "Live"
        case .partial:
            return "Partial"
        case .signedOut:
            return "Sign in required"
        case .failed:
            return "Unavailable"
        case .cached:
            return "Saved"
        }
    }

    private var resetCountDetail: String {
        switch store.resetCountState {
        case .loading:
            return "Checking"
        case .unavailable:
            return "Count unavailable"
        case .known(let count):
            return "\(count) available"
        }
    }

    private func resetIconName(for urgency: ResetExpiryUrgency) -> String {
        switch urgency.level {
        case .normal:
            return "calendar.badge.clock"
        case .approaching, .soon:
            return "clock.badge.exclamationmark"
        case .urgent, .expired:
            return "exclamationmark.octagon.fill"
        case .inactive:
            return "clock.badge.xmark"
        case .unknown:
            return "calendar.badge.questionmark"
        }
    }

    @ViewBuilder
    private func advice(_ provider: String, nudge: UsageNudge, symbol: String, action: @escaping () -> Void) -> some View {
        if shortDisplay {
            Button(action: action) {
                Label("\(provider) · \(nudge.title)", systemImage: symbol)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(nudge.tone.foreground)
            }
            .help(nudge.message)
            .accessibilityHint(nudge.message)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Text("\(provider) reset advice").font(CodexStyle.Typography.menuRowMeta)
                nudgeRow(nudge, symbol: symbol)
            }
        }
    }

    private func nudgeRow(_ nudge: UsageNudge, symbol: String) -> some View {
        HStack(alignment: .top, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: symbol, tone: nudge.tone, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(nudge.title)
                        .font(CodexStyle.Typography.menuRowTitle)
                        .lineLimit(1)
                        .layoutPriority(1)

                    Spacer(minLength: 6)

                    Text(nudge.detail)
                        .font(CodexStyle.Typography.menuRowMeta)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                }

                Text(nudge.message)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .codexRow(background: nudge.tone.background, border: nudge.tone.border, minHeight: 66)
    }

    private var emptyResetRow: some View {
        HStack(spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: emptyResetIconName, tone: .muted, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 2) {
                Text(emptyResetTitle)
                    .font(CodexStyle.Typography.menuRowTitle)
                    .foregroundStyle(CodexPalette.primaryText)

                Text(emptyResetDetail)
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(1)
            }

            Spacer()
        }
        .codexRow(minHeight: 48)
    }

    private var emptyResetIconName: String {
        switch store.resetCountState {
        case .loading:
            return "arrow.clockwise"
        case .unavailable:
            return "questionmark.circle"
        case .known:
            return "checkmark.seal"
        }
    }

    private var emptyResetTitle: String {
        switch store.resetCountState {
        case .loading:
            return "Checking reset credits"
        case .unavailable:
            return "Reset count unavailable"
        case .known:
            return "No reset credits available"
        }
    }

    private var emptyResetDetail: String {
        switch store.resetCountState {
        case .loading:
            return "Waiting for Codex to respond."
        case .unavailable:
            return "Refresh to try again."
        case .known:
            return "Codex reported none."
        }
    }

    @ViewBuilder
    private func errorRow(_ message: String) -> some View {
        if shortDisplay {
            Button(action: showDashboard) {
                Label("Codex check failed · Show details", systemImage: "exclamationmark.triangle.fill")
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.warningText)
            }
            .help(message)
            .accessibilityHint(message)
        } else {
            errorBanner(message)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CodexIconBadge(systemName: "exclamationmark.triangle.fill", tone: .warning, size: 24, symbolSize: 13)
                .frame(width: CodexStyle.Size.menuIconColumn)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(CodexPalette.primaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help(message)
            Spacer()
            Button("Details", action: showDashboard)
                .accessibilityLabel("Show Codex error details")
        }
        .codexRow(background: CodexTone.warning.background, border: CodexTone.warning.border, minHeight: 50)
    }

    private func remainingText(_ value: Int?) -> String {
        guard let value else {
            return "Unknown"
        }
        return "\(value)% left"
    }

    private func resetText(_ window: UsageLimitDisplay) -> String {
        if let resetDate = window.window.resetDate {
            return "Resets \(DateFormatting.weekdayDate(resetDate)), \(DateFormatting.timeOnly(resetDate))"
        }
        guard let seconds = window.window.resetAfterSeconds else {
            return "Reset time unavailable"
        }
        let duration = DateFormatting.duration(seconds: seconds)
        return duration == "now" ? "Resets now" : "Resets in \(duration)"
    }

    private func showDashboard() {
        selectDashboard()
        showMainWindow()
    }

    func selectDashboard() {
        store.select(.active)
        claudeStore.showingClaude = false
    }

    private func showClaudeDetails() {
        claudeStore.showingClaude = true
        showMainWindow()
    }

    private func showMainWindow() {
        mainWindowController.show {
            openWindow(id: "main")
        }
    }
}
