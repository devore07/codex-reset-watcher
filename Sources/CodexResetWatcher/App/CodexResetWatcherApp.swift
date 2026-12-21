import AppKit
import SwiftUI

@main
struct CodexResetWatcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("appearanceMode") private var appearanceModeRawValue = CodexAppearanceMode.auto.rawValue
    @AppStorage("menuViewMode") private var menuViewModeRawValue = MenuViewMode.compact.rawValue
    @StateObject private var store = ResetCreditsStore()
    @StateObject private var claudeStore = ClaudeUsageStore()
    @StateObject private var mainWindowController = MainWindowController()
    @Environment(\.openWindow) private var openWindow
    @StateObject private var notifications = UsageNotifications()
    @StateObject private var updates = AppUpdates()

    private var appearanceMode: CodexAppearanceMode {
        CodexAppearanceMode(rawValue: appearanceModeRawValue) ?? .auto
    }

    var body: some Scene {
        WindowGroup("Codex Reset Watcher", id: "main") {
            ContentView(store: store, claudeStore: claudeStore, appearanceModeRawValue: $appearanceModeRawValue)
                .preferredColorScheme(appearanceMode.colorScheme)
                .onAppear {
                    applyAppearanceMode()
                }
                .onChange(of: appearanceModeRawValue) {
                    applyAppearanceMode()
                }
                .background {
                    MainWindowReader { window in
                        mainWindowController.register(window)
                    }
                }
                .frame(
                    minWidth: CodexStyle.Size.mainWindowMinWidth,
                    idealWidth: CodexStyle.Size.mainWindowDefaultWidth,
                    minHeight: CodexStyle.Size.mainWindowMinHeight,
                    idealHeight: CodexStyle.Size.mainWindowDefaultHeight
                )
                .task {
                    store.start()
                    claudeStore.start()
                }
        }
        .defaultSize(
            width: CodexStyle.Size.mainWindowDefaultWidth,
            height: CodexStyle.Size.mainWindowDefaultHeight
        )
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…", action: updates.check)
                    .disabled(!updates.canCheck)
            }
            CommandMenu("Codex Reset Watcher") {
                Button("Show Dashboard") {
                    store.select(.active)
                    claudeStore.showingClaude = false
                    showMainWindow()
                }
                .keyboardShortcut("1")
                Button("Show Claude Subscription") {
                    claudeStore.showingClaude = true
                    showMainWindow()
                }
                .keyboardShortcut("2")
                Divider()
                Button("Refresh") {
                    claudeStore.requestRefresh()
                    Task {
                        await store.refresh()
                    }
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }

        MenuBarExtra {
            MenuBarStatusView(
                store: store,
                claudeStore: claudeStore,
                mainWindowController: mainWindowController,
                appearanceModeRawValue: $appearanceModeRawValue,
                menuViewModeRawValue: $menuViewModeRawValue
            )
            .preferredColorScheme(appearanceMode.colorScheme)
            .onAppear {
                applyAppearanceMode()
                claudeStore.reload()
            }
            .onChange(of: appearanceModeRawValue) {
                applyAppearanceMode()
            }
            .task {
                store.start()
                claudeStore.start()
            }
        } label: {
            WeeklyMenuBarLabel(store: store, claudeStore: claudeStore)
                .onAppear {
                    appDelegate.showMainWindow = showMainWindow
                    StreamDeckBridge.start(codex: store, claude: claudeStore)
                }
                .onReceive(claudeStore.$now) { now in
                    guard notifications.enabled else { return }
                    Task { await notifications.check(codex: store, claude: claudeStore, now: now) }
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            WatcherSettingsView(notifications: notifications, updates: updates)
                .preferredColorScheme(appearanceMode.colorScheme)
        }
    }

    private func showMainWindow() {
        mainWindowController.show { openWindow(id: "main") }
    }

    private func applyAppearanceMode() {
        NSApp.appearance = appearanceMode.nsAppearance
    }
}
