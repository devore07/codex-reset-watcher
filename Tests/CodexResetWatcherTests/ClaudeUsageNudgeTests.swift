import ClaudeUsageCore
import XCTest

@testable import CodexResetWatcher

@MainActor
final class ClaudeUsageNudgeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func nudge(
        weekly: Double? = 50, days: Double? = 5, fiveHour: Double? = nil, hours: Double = 3, fable: Double? = nil,
        resets: [(ClaudeLimitReset.Kind, Int)]? = [], expiresIn: Double = 30 * 86_400, isCurrent: Bool = true
    ) -> UsageNudge {
        func window(_ left: Double?, _ seconds: Double?) -> ClaudeUsageWindow {
            ClaudeUsageWindow(usedPercentage: left.map { 100 - $0 }, resetsAt: seconds.map { now.timeIntervalSince1970 + $0 })
        }
        return .claude(
            report: ClaudeUsageReport(
                receivedAt: now, fiveHour: fiveHour.map { window($0, hours * 3600) },
                sevenDay: window(weekly, days.map { $0 * 86_400 }),
                fableWeekly: fable.map { [ClaudeFableWindow(model: .fable, window: window($0, 3 * 86_400))] } ?? []),
            resets: resets?.map { ClaudeLimitReset(kind: $0.0, count: $0.1, expiresAt: now.addingTimeInterval(expiresIn)) },
            isCurrent: isCurrent, now: now)
    }

    func testUnknownAndOldReadingsGiveNoAdvice() {
        for value in [nudge(isCurrent: false), nudge(weekly: nil), nudge(days: -1), nudge(resets: nil)] {
            XCTAssertEqual(value.tier, .unavailable)
        }
        XCTAssertEqual(nudge().tier, .noResets)
        XCTAssertEqual(nudge(days: nil, resets: [(.weekly, 1)]).title, "Reset timing unclear")
    }

    func testReachedLimitsCountOnlyResetsThatRestoreThem() {
        XCTAssertEqual(nudge(weekly: 0, resets: [(.weekly, 1), (.full, 1), (.fable, 3)]).detail, "2 resets available")
        let fableOnly = nudge(weekly: 0, resets: [(.fable, 3)])
        XCTAssertEqual(fableOnly.title, "Wait for the weekly limit")
        XCTAssertTrue(fableOnly.message.contains("Fable resets do not restore"))
        XCTAssertTrue(nudge(weekly: 0, resets: nil).message.contains("could not be checked"))
        XCTAssertEqual(nudge(fiveHour: 0, resets: [(.weekly, 2)]).title, "Wait for the 5-hour limit")
        XCTAssertTrue(nudge(fiveHour: 0, resets: [(.fable, 1)]).message.contains("may also refill"))
        XCTAssertEqual(nudge(fiveHour: 0, resets: [(.fiveHour, 1)]).detail, "1 reset available")
        XCTAssertEqual(nudge(fable: 0, resets: [(.fable, 3)]).detail, "3 resets available")
        XCTAssertEqual(nudge(fable: 0, resets: [(.weekly, 1)]).tier, .noResets)
    }

    func testCapacityAndExpiryTiers() {
        XCTAssertEqual(nudge(resets: [(.fable, 1)], expiresIn: 86_000).title, "Fable reset expires soon")
        XCTAssertEqual(nudge(weekly: 10, resets: [(.weekly, 2)]).tier, .spend)
        XCTAssertEqual(nudge(weekly: 20, resets: [(.weekly, 1)]).tier, .useIfBlocked)
        XCTAssertEqual(nudge(weekly: 20, resets: [(.fable, 3)]).tier, .noResets)
        XCTAssertEqual(nudge(weekly: 40, days: 2, resets: [(.weekly, 1)]).tier, .hold)
        XCTAssertEqual(nudge(weekly: 40, days: 2, resets: [(.fable, 1)]).tier, .steady)
        XCTAssertEqual(nudge(fiveHour: 10, hours: 1, resets: [(.fiveHour, 1)]).tier, .waitFiveHour)
        XCTAssertEqual(nudge(fiveHour: 10, resets: [(.fiveHour, 1)]).tier, .deadline)
        XCTAssertEqual(nudge(fiveHour: 10, resets: [(.weekly, 1)]).tier, .waitFiveHour)
        XCTAssertEqual(nudge(resets: [(.weekly, 1)]).tier, .steady)
    }
}
