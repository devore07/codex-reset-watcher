import AppKit
import SwiftUI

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

            if !isCompact, provider.includesCodex { header }

            Divider()

            Group {
                if isCompact {
                    CompactUsageSummary(
                        detail: detail, claudeStore: claudeStore,
                        onShowAllResets: { showMainWindow() })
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
            ForEach(provider.includesCodex ? store.errorMessages : [], id: \.self) { message in
                errorRow(message)
            }

            displaySettingsSection

            Divider()

            currentLimitsSection
            if provider.includesCodex || claudeStore.showsLimitResets {
                resetRows

                Divider()

                HStack(alignment: .top, spacing: CodexStyle.Spacing.section) {
                    if provider.includesCodex {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Codex reset advice").font(CodexStyle.Typography.menuRowMeta)
                            nudgeRow(store.nudge, symbol: store.statusSymbolName)
                        }
                    }
                    if provider.includesClaude, let claudeNudge = claudeStore.nudge {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Claude reset advice").font(CodexStyle.Typography.menuRowMeta)
                            nudgeRow(claudeNudge, symbol: claudeNudge.symbolName)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if isCompact {
                CodexSegmentedPicker("Appearance", selection: appearanceModeSelection) {
                    ForEach(CodexAppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .frame(width: CodexStyle.Size.menuControlWidth)
            }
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
                Text("Codex").font(CodexStyle.Typography.menuRowTitle)
                Spacer()
                Text(currentLimitsDetail).font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
            }

            if store.usageWindows.isEmpty {
                emptyLimitsRow
            } else {
                ForEach(store.usageWindows) { window in
                    limitRow(window)
                }
            }
        }
    }

    private var claudeLimitsGroup: some View {
        VStack(alignment: .leading, spacing: CodexStyle.Spacing.tight) {
            ClaudeUsageRows(
                store: claudeStore,
                openDetails: {
                    claudeStore.showingClaude = true
                    showMainWindow()
                })
            if claudeStore.report == nil {
                Button(claudeStore.connected ? "Claude details" : "Connect Claude") {
                    claudeStore.showingClaude = true
                    showMainWindow()
                }
                .font(CodexStyle.Typography.menuRowMeta)
            }
        }
    }

    private var displaySettingsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            menuSectionHeader(MenuBarSection.displaySettings.rawValue)
            appearanceRow
        }
    }

    private var header: some View {
        HStack(spacing: CodexStyle.Spacing.rowGap) {
            CodexArtworkThumbnail(compact: true)
                .frame(width: CodexStyle.Size.menuArtworkWidth, height: CodexStyle.Size.menuArtworkHeight)
            VStack(alignment: .leading, spacing: 3) {
                Text("Codex: \(store.accountDisplayLabel)")
                    .font(CodexStyle.Typography.menuRowMeta)
                    .lineLimit(1).truncationMode(.middle)
                Text(
                    DateFormatting.usageUpdated(
                        store.usageCapturedAt,
                        old: UsageFreshness.isOld(
                            capturedAt: store.usageCapturedAt, hasError: store.usageErrorMessage != nil, now: claudeStore.now))
                )
                .font(CodexStyle.Typography.menuRowMeta)
                .foregroundStyle(CodexPalette.secondaryText)
            }
            Spacer()
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var appearanceRow: some View {
        HStack(spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(systemName: "circle.lefthalf.filled", tone: .muted, size: 24, symbolSize: CodexStyle.Icon.menu)
                .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 2) {
                Text("Appearance")
                    .font(CodexStyle.Typography.menuRowTitle)
                    .foregroundStyle(CodexPalette.primaryText)
                    .lineLimit(1)
                Text("Light, dark, or system")
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(1)
            }

            Spacer()

            CodexSegmentedPicker("Appearance", selection: appearanceModeSelection) {
                ForEach(CodexAppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .frame(width: CodexStyle.Size.menuControlWidth)
        }
        .codexRow(minHeight: 50)
    }

    private func limitRow(_ window: UsageLimitDisplay) -> some View {
        return HStack(alignment: .center, spacing: CodexStyle.Spacing.rowGap) {
            CodexIconBadge(
                systemName: window.kind == .weekly ? "calendar" : "clock",
                tone: limitTone(window),
                size: 24,
                symbolSize: CodexStyle.Icon.menu
            )
            .frame(width: CodexStyle.Size.menuIconColumn)

            VStack(alignment: .leading, spacing: 4) {
                Text(window.title)
                    .font(CodexStyle.Typography.menuRowTitle)
                    .lineLimit(1)
                Text(limitSubtitle(window))
                    .font(CodexStyle.Typography.menuRowMeta)
                    .foregroundStyle(CodexPalette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                LimitMeterView(
                    label: "\(window.title) remaining",
                    remainingPercent: window.remainingPercent,
                    tone: limitTone(window),
                    height: CodexStyle.Meter.menuHeight
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Text(limitMetricText(window))
                .font(CodexStyle.Typography.menuMetric)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: CodexStyle.Size.menuMetricColumn, alignment: .trailing)
        }
        .codexRow(isSelected: window.kind == .weekly, minHeight: 56)
    }

    private var resetRows: some View {
        VStack(alignment: .leading, spacing: 7) {
            if provider == .claude {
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
            ForEach(detail.resetRows(limit: ResetRow.menuLimit)) { row in
                if let credit = row.credit {
                    resetExpiryRow(title: "Reset \(row.ordinal)", credit: credit)
                } else {
                    missingResetExpiryRow(ordinal: row.ordinal)
                }
            }
        }

        if detail.totalResetCount > ResetRow.menuLimit {
            moreResetsRow
        }

        if detail.totalResetCount == 0, store.creditsErrorMessage == nil {
            emptyResetRow
        }
    }

    @ViewBuilder
    private var claudeResetRows: some View {
        let cards = claudeStore.limitResetCards
        ForEach(cards.prefix(ResetRow.menuLimit)) { card in
            resetExpiryRow(title: card.title ?? "Reset", credit: card)
        }
        if cards.count > ResetRow.menuLimit {
            Button("Show all reset expirations") {
                claudeStore.showingClaude = true
                showMainWindow()
            }
            .font(CodexStyle.Typography.menuRowMeta)
        }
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

    private var moreResetsRow: some View {
        Button {
            showMainWindow()
        } label: {
            HStack(alignment: .center, spacing: CodexStyle.Spacing.rowGap) {
                CodexIconBadge(systemName: "ellipsis", tone: .muted, size: 24, symbolSize: CodexStyle.Icon.menu)
                    .frame(width: CodexStyle.Size.menuIconColumn)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(hiddenResetCreditCount) more reset \(hiddenResetCreditCount == 1 ? "credit" : "credits")")
                        .font(CodexStyle.Typography.menuRowTitle)
                        .foregroundStyle(CodexPalette.primaryText)
                        .lineLimit(1)

                    Text(hiddenResetCreditDetail)
                        .font(CodexStyle.Typography.menuRowMeta)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let nextHiddenExpiry {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(DateFormatting.weekdayDate(nextHiddenExpiry))
                        Text(DateFormatting.timeOnly(nextHiddenExpiry))
                    }
                    .font(CodexStyle.Typography.menuDate)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: CodexStyle.Size.menuDateColumn, alignment: .trailing)
                } else {
                    Text("Desktop")
                        .font(CodexStyle.Typography.menuRowMeta)
                        .foregroundStyle(CodexPalette.secondaryText)
                        .lineLimit(1)
                        .frame(width: CodexStyle.Size.menuDateColumn, alignment: .trailing)
                }
            }
        }
        .buttonStyle(.plain)
        .codexRow(minHeight: 50)
    }

    private var hiddenResetCreditCount: Int {
        max(0, detail.totalResetCount - ResetRow.menuLimit)
    }

    private var nextHiddenExpiry: Date? {
        detail.credits.dropFirst(ResetRow.menuLimit).first?.expiresAt
    }

    private var hiddenResetCreditDetail: String {
        if nextHiddenExpiry != nil {
            return "Next additional expiry"
        }
        return "Some dates unavailable"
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
            return "Sign in to Codex"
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
            return "Sign in, then refresh."
        case .partial, .failed:
            return "Refresh to try the live check again."
        case .live, .cached:
            return "Codex did not return a usable limit."
        }
    }

    private var currentLimitsDetail: String {
        if store.usage != nil,
            UsageFreshness.isOld(capturedAt: store.usageCapturedAt, hasError: store.usageErrorMessage != nil, now: claudeStore.now)
        {
            return "Old reading"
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

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CodexIconBadge(systemName: "exclamationmark.triangle.fill", tone: .warning, size: 24, symbolSize: 13)
                .frame(width: CodexStyle.Size.menuIconColumn)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(CodexPalette.primaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .codexRow(background: CodexTone.warning.background, border: CodexTone.warning.border, minHeight: 50)
    }

    private func limitTone(_ window: UsageLimitDisplay) -> CodexTone {
        if window.limitReached {
            return .danger
        }
        return CodexTone.usage(remainingPercent: window.remainingPercent)
    }

    private func limitMetricText(_ window: UsageLimitDisplay) -> String {
        if window.limitReached {
            return "Blocked"
        }
        return remainingText(window.remainingPercent)
    }

    private func limitSubtitle(_ window: UsageLimitDisplay) -> String {
        if window.limitReached {
            return "Blocked · \(resetText(window))"
        }
        if window.kind == .weekly {
            return "Menu bar · \(selectedResetText(window))"
        }
        return resetText(window)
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

    private func selectedResetText(_ window: UsageLimitDisplay) -> String {
        guard let resetDate = window.window.resetDate else {
            guard let seconds = window.window.resetAfterSeconds else {
                return "reset time unavailable"
            }
            let duration = DateFormatting.duration(seconds: seconds)
            return duration == "now" ? "resets now" : "resets in \(duration)"
        }

        switch window.kind {
        case .weekly:
            return "resets \(DateFormatting.weekdayName(resetDate))"
        case .fiveHour:
            return "resets \(DateFormatting.timeOnly(resetDate))"
        case .generic:
            return "resets \(DateFormatting.weekdayDate(resetDate))"
        }
    }

    private func showMainWindow() {
        mainWindowController.show {
            openWindow(id: "main")
        }
    }
}
