import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static let showDockIconKey = "showDockIcon"
    var showMainWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.applyDockIconPreference()
        if !Self.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent) {
            NSApp.activate(ignoringOtherApps: true)
        }
        UNUserNotificationCenter.current().delegate = self
    }

    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    @MainActor
    static func applyDockIconPreference(defaults: UserDefaults = .standard) {
        let visible = defaults.object(forKey: showDockIconKey) as? Bool ?? true
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
    }

    /// Live Settings change; activating keeps Settings in front when the policy switches.
    @MainActor
    static func setDockIconVisible(_ visible: Bool) {
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
        NSApp.activate(ignoringOtherApps: true)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    // Reopen from Spotlight or Finder must work even when the Dock icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Launch Services can restore the Dock icon while reopening a hidden app.
        Self.applyDockIconPreference()
        guard let showMainWindow else { return true }
        showMainWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
