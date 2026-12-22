import ServiceManagement
import SwiftUI

struct WatcherSettingsView: View {
    @ObservedObject var notifications: UsageNotifications
    @ObservedObject var updates: AppUpdates
    @AppStorage(AppDelegate.showDockIconKey) private var showDockIcon = true
    @AppStorage(MenuBarProvider.key) private var menuBarProvider = MenuBarProvider.alternate
    @AppStorage(WeeklyMenuBarPresentation.percentageOnlyKey) private var percentageOnly = false
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var showingChanges = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section("General") {
                Toggle("Show Dock icon", isOn: $showDockIcon)
                    .onChange(of: showDockIcon) { _, visible in AppDelegate.setDockIconVisible(visible) }
                if !showDockIcon { caption("Use the menu bar to open the app, change settings or quit.") }
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                        set: { value in setLaunchAtLogin(value) }))
                if loginStatus == .requiresApproval {
                    Text("Approval required in macOS Login Items.")
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError { Text(loginError).foregroundStyle(CodexPalette.warningText) }
            }
            Section("Menu bar") {
                Picker("Show", selection: $menuBarProvider) {
                    ForEach(MenuBarProvider.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityLabel("Menu bar provider")
                caption(
                    menuBarProvider == .alternate
                        ? "Switches every 10 seconds when Claude is connected."
                        : "The dashboard still shows both providers.")
                Toggle("Show only the icon and percentage left", isOn: $percentageOnly)
            }
            Section("Notifications") {
                Toggle(
                    "Enable notifications",
                    isOn: Binding(
                        get: { notifications.enabled },
                        set: { value in Task { await notifications.setEnabled(value) } })
                )
                .disabled(notifications.requestingPermission)
                if notifications.enabled {
                    Toggle("Low remaining capacity", isOn: $notifications.lowUsageEnabled)
                    if notifications.lowUsageEnabled {
                        Picker("Remaining capacity", selection: $notifications.threshold) {
                            ForEach([10, 20, 25], id: \.self) { value in Text("\(value)% or less").tag(value) }
                        }
                    }
                    Toggle("Codex reset expires within 24 hours", isOn: $notifications.expiryEnabled)
                }
                caption("Quiet alerts for low capacity and expiring resets while the app runs.")
                if let message = notifications.message {
                    Text(message).foregroundStyle(CodexPalette.warningText)
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            Section("Updates") {
                if let version = updates.version {
                    HStack {
                        Text("Version \(version)")
                        Spacer()
                        if let summary = updates.releaseSummary {
                            Button("What’s New") { showingChanges = true }
                                .popover(isPresented: $showingChanges) {
                                    VStack(alignment: .leading, spacing: CodexStyle.Spacing.desktopStack) {
                                        Text("What’s New in \(version)").font(CodexStyle.Typography.bodyStrong)
                                        Text(summary).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(width: 288, alignment: .leading)
                                    .padding(CodexStyle.Spacing.panel)
                                }
                        }
                        Button("Check for Updates…", action: updates.check)
                            .disabled(!updates.canCheck)
                    }
                    Toggle(isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) })) {
                        Text("Check daily")
                        caption("Checks GitHub for signed updates. You choose when to install.")
                    }
                    LabeledContent("Last successful check") {
                        Text(updates.lastSuccessfulCheck?.formatted(date: .abbreviated, time: .shortened) ?? "None yet")
                            .foregroundStyle(CodexPalette.secondaryText)
                    }
                } else {
                    Text("Open the packaged app to check for updates.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .codexWindowSurface()
        .codexButtonStyle()
        .frame(width: 500, height: 610)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            loginStatus = SMAppService.mainApp.status
            await notifications.refreshAuthorization()
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(CodexStyle.Typography.caption)
            .foregroundStyle(CodexPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Could not change launch at login. Keep the app in a stable location and check macOS Login Items."
        }
        loginStatus = SMAppService.mainApp.status
    }
}
