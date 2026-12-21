import ClaudeUsageCore
import Foundation
import XCTest

@testable import CodexResetWatcher

final class ClaudeUsageStoreTests: XCTestCase {
    private func fixture() throws -> (ClaudeConnectionManager, URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("helper")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        return (ClaudeConnectionManager(directory: root.appendingPathComponent("bridge")), root.appendingPathComponent("config"), helper)
    }

    @MainActor
    func testTerminalHelperUpdateRequiresConfirmationAndRechecksStatusLine() async throws {
        let (manager, config, helper) = try fixture()
        try manager.connect(configurationDirectory: config, bundledHelper: helper, version: "2.1.251")
        let revision = Data("#!/bin/sh\nexit 1\n".utf8)
        try revision.write(to: helper)
        let store = ClaudeUsageStore(manager: manager, bundledHelper: helper)
        store.reload()
        XCTAssertTrue(store.helperUpdateAvailable)
        XCTAssertNotEqual(try Data(contentsOf: manager.helperURL), revision)
        await store.updateHelper()
        XCTAssertFalse(store.helperUpdateAvailable)
        XCTAssertEqual(try Data(contentsOf: manager.helperURL), revision)
        try FileManager.default.removeItem(at: manager.helperURL)
        store.reload()
        XCTAssertFalse(store.helperUpdateAvailable, "Ordinary refreshes should not recompare binaries")
        let restarted = ClaudeUsageStore(manager: manager, bundledHelper: helper)
        restarted.reload()
        XCTAssertTrue(restarted.helperUpdateAvailable)
        try Data("{}".utf8).write(to: config.appendingPathComponent("settings.json"))
        await restarted.updateHelper()
        XCTAssertTrue(restarted.configurationChanged)
        XCTAssertFalse(restarted.helperUpdateAvailable)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.helperURL.path))
    }

    @MainActor
    func testConnectionWaitingPartialOldAndMissingReports() async throws {
        let (manager, config, helper) = try fixture()
        let store = ClaudeUsageStore(manager: manager)
        store.reload()
        XCTAssertEqual(store.statusTitle, "Connect Claude")
        try manager.connect(configurationDirectory: config, bundledHelper: helper, version: "2.1.251")
        store.reload()
        XCTAssertEqual(store.statusTitle, "Waiting for Claude Code")
        try manager.record(statusLine: Data("{}".utf8))
        store.reload()
        XCTAssertEqual(store.statusTitle, "Waiting for Claude Code")
        XCTAssertNil(store.errorMessage)
        try manager.record(statusLine: Data("malformed input".utf8))
        store.reload()
        XCTAssertEqual(store.statusTitle, "Claude usage unavailable")
        let now = Date()
        try manager.record(statusLine: Data(#"{"rate_limits":{"five_hour":{"used_percentage":42}}}"#.utf8), now: now)
        store.reload(at: now)
        XCTAssertEqual(store.statusTitle, "Partial usage report")
        XCTAssertEqual(store.report?.fiveHour?.remainingPercentage, 58)
        store.reload(at: now.addingTimeInterval(300))
        XCTAssertEqual(store.statusTitle, "Last reported")
        XCTAssertEqual(store.report?.receivedAt, now.timeIntervalSince1970)
        try Data("malformed".utf8).write(to: manager.reportURL)
        store.reload(at: now.addingTimeInterval(301))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertEqual(store.report?.receivedAt, now.timeIntervalSince1970)
        XCTAssertEqual(store.report?.fiveHour?.remainingPercentage, 58)
        try FileManager.default.removeItem(at: manager.reportURL)
        store.reload()
        XCTAssertNotNil(store.errorMessage)
        store.disconnect()
        XCTAssertNil(store.report)
        XCTAssertFalse(store.connected)
    }

    @MainActor
    func testTerminalAlertsAndMenuAgeTogetherAtFiveMinutes() async throws {
        let (manager, config, helper) = try fixture()
        try manager.connect(configurationDirectory: config, bundledHelper: helper, version: "2.1.251")
        let received = Date(timeIntervalSince1970: 1_800_000_000)
        try manager.record(statusLine: Data(#"{"rate_limits":{"seven_day":{"used_percentage":88}}}"#.utf8), now: received)
        let claude = ClaudeUsageStore(manager: manager)
        let codex = ResetCreditsStore(
            client: CodexAPIClient(codexHome: config.appendingPathComponent("missing-codex")),
            snapshotPersistence: AccountSnapshotPersistence(fileURL: config.appendingPathComponent("snapshots.json"), salt: "test"))
        let suite = "claude-notifications-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "notificationsEnabled")
        var delivered = 0
        let notifications = UsageNotifications(defaults: defaults, authorized: { true }, deliver: { _ in delivered += 1 })
        // Exercise the stale cases first so deduplication cannot mask an incorrect alert.
        for age in [300.0, 330, 359, 360, 299] {
            let now = received.addingTimeInterval(age)
            claude.reload(at: now)
            let title = WeeklyMenuBarPresentation.claude(report: claude.report, hasError: false, now: now).title
            XCTAssertEqual(title.contains("*"), age >= 300)
            XCTAssertEqual(claude.statusTitle == "Last reported", age >= 300)
            await notifications.check(codex: codex, claude: claude, now: now)
            XCTAssertEqual(delivered, age >= 300 ? 0 : 1)
        }
    }

    @MainActor
    func testIncomingMissingWindowDoesNotReusePriorWindowAndCodexIsIndependent() async throws {
        let (manager, config, helper) = try fixture()
        try manager.connect(configurationDirectory: config, bundledHelper: helper, version: "2.1.251")
        let now = Date()
        try manager.record(
            statusLine: Data(#"{"rate_limits":{"five_hour":{"used_percentage":20},"seven_day":{"used_percentage":40}}}"#.utf8), now: now)
        let store = ClaudeUsageStore(manager: manager)
        store.reload(at: now)
        XCTAssertEqual(store.statusTitle, "Reported by Claude Code")
        try manager.record(statusLine: Data(#"{"rate_limits":{"seven_day":{"used_percentage":45}}}"#.utf8), now: now.addingTimeInterval(1))
        store.reload(at: now.addingTimeInterval(1))
        XCTAssertNil(store.report?.fiveHour)
        XCTAssertEqual(store.report?.sevenDay?.remainingPercentage, 55)
        let codex = ResetCreditsStore(
            client: CodexAPIClient(codexHome: config.appendingPathComponent("missing-codex")),
            snapshotPersistence: AccountSnapshotPersistence(fileURL: config.appendingPathComponent("snapshots.json"), salt: "test")
        )
        await codex.refresh()
        XCTAssertEqual(codex.menuBarTitle, "--% | week")
        XCTAssertEqual(store.report?.sevenDay?.remainingPercentage, 55)
        XCTAssertNil(store.errorMessage)
    }

    @MainActor
    func testDirectoryObservationSeesAtomicReportReplacement() async throws {
        let (manager, config, helper) = try fixture()
        try manager.connect(configurationDirectory: config, bundledHelper: helper, version: "2.1.251")
        let store = ClaudeUsageStore(manager: manager)
        store.start()
        try manager.record(statusLine: Data(#"{"rate_limits":{"five_hour":{"used_percentage":20}}}"#.utf8))
        // The periodic fallback is 15 seconds; this proves directory events handle atomic rename.
        for _ in 0..<20 where store.report == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(store.report?.fiveHour?.remainingPercentage, 80)
        try manager.record(statusLine: Data(#"{"rate_limits":{"five_hour":{"used_percentage":70}}}"#.utf8))
        for _ in 0..<20 where store.report?.fiveHour?.usedPercentage != 70 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(store.report?.fiveHour?.remainingPercentage, 30)
    }
}
