import Sparkle
import XCTest

@testable import CodexResetWatcher

final class AppUpdatesTests: XCTestCase {
    @MainActor
    func testUpdateAttemptsDoNotSubstituteForVerifiedChecks() throws {
        let name = "watcher-updates-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Date(), forKey: "SULastCheckTime")
        XCTAssertNil(AppUpdates(defaults: defaults).lastSuccessfulCheck)
        let verified = Date(timeIntervalSince1970: 1_800_000_000)
        defaults.set(verified, forKey: "lastVerifiedUpdateCheck")
        XCTAssertEqual(AppUpdates(defaults: defaults).lastSuccessfulCheck, verified)
    }

    @MainActor
    func testUpdatePolicyIsWiredToSparkle() {
        XCTAssertEqual(AppUpdates.feed, "https://github.com/devore07/codex-reset-watcher/releases/latest/download/appcast.xml")
        let updates = AppUpdates()
        XCTAssertTrue(updates.responds(to: NSSelectorFromString("feedURLStringForUpdater:")))
        XCTAssertTrue(updates.responds(to: NSSelectorFromString("updater:didFinishLoadingAppcast:")))
        XCTAssertTrue(updates.responds(to: NSSelectorFromString("updater:shouldProceedWithUpdate:updateCheck:error:")))
    }

    @MainActor
    func testOnlyNewerStableVersionsFromTheForkAreEligible() {
        let root = "https://github.com/devore07/codex-reset-watcher/releases/download"
        func eligible(_ version: String, display: String? = nil, path: String? = nil) -> Bool {
            AppUpdates.isRelease(
                version: version, display: display ?? version,
                url: URL(string: path ?? "\(root)/v\(version)/Codex.Reset.Watcher.v\(version).zip"))
                && AppUpdates.isNewer(version, than: "0.11.5")
        }
        XCTAssertTrue(eligible("0.11.10"))
        XCTAssertTrue(eligible("1.0.0"))
        for version in ["0.11.4", "0.11.5", "0.2.50", "1", "1.00.1", "v1.2.3", "1.0.0-beta", "1.0.0+1", "1.0.0/other"] {
            XCTAssertFalse(eligible(version), version)
        }
        XCTAssertFalse(eligible("0.12.0", display: "0.11.5"))
        let asset = "\(root)/v0.12.0/Codex.Reset.Watcher.v0.12.0.zip"
        XCTAssertTrue(AppUpdates.isRelease(version: "0.12.0", display: "0.12.0", url: URL(string: asset)))
        XCTAssertFalse(AppUpdates.isNewer("0.12.0", than: "0.12.0"))
        for path in [
            asset.replacingOccurrences(of: "https:", with: "http:"),
            asset.replacingOccurrences(of: "devore07", with: "jordan-edai"),
            asset.replacingOccurrences(of: "github.com", with: "github.com.example.org"),
            asset.replacingOccurrences(of: "v0.12.0.zip", with: "v0.11.9.zip"),
            asset + "?redirect=1", asset + "#fragment", asset + ".pkg",
        ] {
            XCTAssertFalse(eligible("0.12.0", path: path))
        }
    }
}
