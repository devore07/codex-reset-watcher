import AppKit
import XCTest

@testable import CodexResetWatcher

final class AppDelegateTests: XCTestCase {
    @MainActor
    func testDockIconPreferenceDefaultsVisibleAndRestoresBothModes() throws {
        let suite = "dock-icon-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let app = NSApplication.shared
        let originalPolicy = app.activationPolicy()
        defer {
            defaults.removePersistentDomain(forName: suite)
            app.setActivationPolicy(originalPolicy)
        }

        AppDelegate.applyDockIconPreference(defaults: defaults)
        XCTAssertEqual(app.activationPolicy(), .regular)

        AppDelegate.setDockIconVisible(false)
        XCTAssertEqual(app.activationPolicy(), .accessory, "A live toggle must use its value before preferences are saved")

        for visible in [false, true] {
            defaults.set(visible, forKey: AppDelegate.showDockIconKey)
            AppDelegate.applyDockIconPreference(defaults: defaults)
            XCTAssertEqual(app.activationPolicy(), visible ? .regular : .accessory)

            let reloadedDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            AppDelegate.applyDockIconPreference(defaults: reloadedDefaults)
            XCTAssertEqual(app.activationPolicy(), visible ? .regular : .accessory)
        }
        XCTAssertFalse(AppDelegate().applicationShouldTerminateAfterLastWindowClosed(app))
    }

    func testOnlyLoginLaunchesSkipActivation() {
        func openEvent(_ property: OSType?) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            if let property {
                event.setParam(NSAppleEventDescriptor(enumCode: property), forKeyword: AEKeyword(keyAEPropData))
            }
            return event
        }
        XCTAssertTrue(AppDelegate.isLoginLaunch(openEvent(OSType(keyAELaunchedAsLogInItem))))
        XCTAssertFalse(AppDelegate.isLoginLaunch(openEvent(nil)))
        XCTAssertFalse(AppDelegate.isLoginLaunch(nil))
    }

    @MainActor
    func testReopenShowsDashboardAndFallsBackBeforeItIsReady() {
        let originalPolicy = NSApplication.shared.activationPolicy()
        defer { NSApplication.shared.setActivationPolicy(originalPolicy) }
        let delegate = AppDelegate()
        XCTAssertTrue(delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: false))
        var shown = 0
        delegate.showMainWindow = { shown += 1 }
        for visible in [false, true] {
            XCTAssertFalse(delegate.applicationShouldHandleReopen(.shared, hasVisibleWindows: visible))
        }
        XCTAssertEqual(shown, 2)
    }
}
