import Sparkle
import XCTest

@testable import CodexResetWatcher

final class AppUpdatesTests: XCTestCase {
    @MainActor
    func testUpdatePolicyIsWiredToSparkle() {
        XCTAssertEqual(AppUpdates.feed, "https://github.com/devore07/codex-reset-watcher/releases/latest/download/appcast.xml")
        let updates = AppUpdates()
        XCTAssertTrue(updates.responds(to: NSSelectorFromString("feedURLStringForUpdater:")))
        XCTAssertTrue(updates.responds(to: NSSelectorFromString("updater:shouldProceedWithUpdate:updateCheck:error:")))
    }

    @MainActor
    func testOnlyNewerStableVersionsFromTheForkAreEligible() {
        let root = "https://github.com/devore07/codex-reset-watcher/releases/download"
        func eligible(_ version: String, display: String? = nil, path: String? = nil) -> Bool {
            AppUpdates.accepts(
                current: "0.11.5", offered: version, display: display ?? version,
                url: URL(string: path ?? "\(root)/v\(version)/Codex.Reset.Watcher.v\(version).zip"))
        }
        XCTAssertTrue(eligible("0.11.10"))
        XCTAssertTrue(eligible("1.0.0"))
        for version in ["0.11.4", "0.11.5", "0.2.50", "1", "1.00.1", "v1.2.3", "1.0.0-beta", "1.0.0+1", "1.0.0/other"] {
            XCTAssertFalse(eligible(version), version)
        }
        XCTAssertFalse(eligible("0.12.0", display: "0.11.5"))
        let asset = "\(root)/v0.12.0/Codex.Reset.Watcher.v0.12.0.zip"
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
