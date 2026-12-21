import ClaudeUsageCore
import XCTest

@testable import CodexResetWatcher

final class StreamDeckBridgeTests: XCTestCase {
    @MainActor
    func testOnlyActiveUsageCrossesTheBridge() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let window = UsageLimitWindow(
            usedPercent: 23, limitWindowSeconds: 604800, resetAfterSeconds: 30, resetAt: nil)
        let weekly = UsageLimitDisplay(
            id: "private", kind: .weekly, title: "private", window: window, limitReached: false)
        let report = ClaudeUsageReport(
            receivedAt: now.addingTimeInterval(-600),
            fiveHour: ClaudeUsageWindow(usedPercentage: 23.1, resetsAt: now.timeIntervalSince1970 + 4),
            sevenDay: ClaudeUsageWindow(usedPercentage: 80, resetsAt: now.timeIntervalSince1970))
        let values = StreamDeckBridge.snapshot(
            windows: [weekly], capturedAt: now, failed: false, blocked: true, report: report,
            claudeFailed: false, now: now)
        XCTAssertEqual(values["codex7"]?.remaining, 77)
        XCTAssertEqual(values["codex7"]?.reset, now.timeIntervalSince1970 + 30)
        XCTAssertEqual(values["codex7"]?.blocked, true)
        XCTAssertEqual(values["claude5"]?.remaining, 76)
        XCTAssertEqual(values["claude5"]?.stale, true)
        XCTAssertNil(values["claude7"]?.remaining)
        let json = try JSONEncoder().encode(values)
        // The separately installed v1 plugin survives app updates. Keep its keys and field names stable.
        XCTAssertLessThan(json.count, 2048)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: [String: Any]])
        XCTAssertEqual(Set(payload.keys), ["codex7", "claude5", "claude7"])
        let fields: Set<String> = ["remaining", "reset", "stale", "blocked", "noLimit"]
        XCTAssertEqual(Set(try XCTUnwrap(payload["codex7"]).keys), fields)
        XCTAssertEqual(Set(try XCTUnwrap(payload["claude5"]).keys), fields)
        XCTAssertEqual(Set(try XCTUnwrap(payload["claude7"]).keys), fields.subtracting(["remaining"]))
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("private"))
        let empty = StreamDeckBridge.snapshot(
            windows: [], capturedAt: nil, failed: true, blocked: false, report: nil, claudeFailed: true,
            now: now)
        XCTAssertTrue(empty.values.allSatisfy { $0.remaining == nil && $0.reset == nil && !$0.noLimit })
    }

    @MainActor
    func testExplicitNoCapAndFailedRefreshStayDistinctFromMissingData() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let report = ClaudeUsageReport(
            receivedAt: now, fiveHour: nil, sevenDay: ClaudeUsageWindow(usedPercentage: 35, resetsAt: nil),
            noFiveHourLimit: true, isDesktop: true)
        let values = StreamDeckBridge.snapshot(
            windows: [], capturedAt: nil, failed: false, blocked: false, report: report,
            claudeFailed: true, now: now)
        XCTAssertEqual(values["claude5"]?.noLimit, true)
        XCTAssertNil(values["claude5"]?.remaining)
        XCTAssertEqual(values["claude7"]?.remaining, 65)
        XCTAssertEqual(values["claude7"]?.stale, true)
        XCTAssertNil(values["codex7"]?.remaining)
    }
}
