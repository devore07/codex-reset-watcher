import ClaudeUsageCore
import Foundation

extension UsageNudge {
    /// Claude resets restore specific limits, so each rule counts only resets that restore the limit in question.
    /// `resets` is nil when availability is unknown; `isCurrent` is false for old or failed readings.
    @MainActor
    static func claude(report: ClaudeUsageReport, resets: [ClaudeLimitReset]?, isCurrent: Bool, now: Date) -> UsageNudge {
        func count(_ kinds: ClaudeLimitReset.Kind...) -> Int {
            (resets ?? []).filter { kinds.contains($0.kind) }.reduce(0) { $0 + $1.count }
        }
        func remaining(_ window: ClaudeUsageWindow?) -> Double? {
            window.flatMap { $0.hasExpired(at: now) ? nil : $0.remainingPercentage }
        }
        func seconds(_ window: ClaudeUsageWindow?) -> Int? {
            window?.resetDate.map { max(0, Int($0.timeIntervalSince(now))) }
        }
        func timing(_ window: ClaudeUsageWindow?) -> String {
            seconds(window).map { "Resets in \(DateFormatting.duration(seconds: $0))" } ?? "Reset time unavailable"
        }
        func available(_ count: Int) -> String { "\(count) \(count == 1 ? "reset" : "resets") available" }

        guard isCurrent, report.sevenDay?.hasExpired(at: now) != true else {
            return UsageNudge(
                tier: .unavailable, title: "Waiting for a current reading",
                message: "The last Claude reading is old, or its reset time has passed. Refresh before using a limit reset.",
                detail: "No live advice")
        }
        guard let weekly = remaining(report.sevenDay) else {
            return UsageNudge(
                tier: .unavailable, title: "Weekly limit unavailable",
                message: "Claude did not report weekly usage, so reset advice is unavailable.", detail: "No weekly reading")
        }
        let fiveHour = remaining(report.fiveHour)
        let weeklyResets = count(.weekly, .full)
        let fiveHourResets = count(.fiveHour, .full)
        let fableResets = count(.fable)
        let fable = report.fableWeekly.compactMap { row in remaining(row.window).map { (window: row.window, left: $0) } }
            .min { $0.left < $1.left }
        let weeklyLeft = "\(Int(weekly.rounded(.down)))% weekly left"

        func blocked(_ name: String, window: ClaudeUsageWindow?, resetCount: Int) -> UsageNudge {
            if resets == nil {
                return UsageNudge(
                    tier: .blocked, title: "\(name) limit reached",
                    message: "Claude's limit resets could not be checked. Open Claude Settings > Usage before deciding.",
                    detail: timing(window))
            }
            if resetCount > 0 {
                return UsageNudge(
                    tier: .blocked, title: "\(name) limit reached",
                    message: "Use a limit reset in Claude if you need to continue now.", detail: available(resetCount))
            }
            return UsageNudge(
                tier: .blocked, title: "Wait for the \(name.lowercased()) limit",
                message: fableResets == 0
                    ? "No limit reset for this limit is available."
                    : name == "Weekly"
                        ? "Fable resets do not restore the weekly limit, and no other reset is available."
                        : "Only Fable resets are available. One may also refill this limit; check Claude Settings > Usage.",
                detail: timing(window))
        }
        if weekly <= 0 { return blocked("Weekly", window: report.sevenDay, resetCount: weeklyResets) }
        if let fiveHour, fiveHour <= 0 { return blocked("5-hour", window: report.fiveHour, resetCount: fiveHourResets) }

        guard let resets else {
            return UsageNudge(
                tier: .unavailable, title: "Limit resets unavailable",
                message: "Usage loaded, but Claude did not return limit resets. Check Claude Settings > Usage.", detail: weeklyLeft)
        }
        if let next = resets.first(where: {
            ResetExpiryUrgency.make(expiresAt: $0.expiresAt, now: now, isAvailable: true).level == .urgent
        }) {
            return UsageNudge(
                tier: .expiringReset, title: "\(next.kind.rawValue) reset expires soon",
                message: "This reset expires within 24 hours. Use it in Claude only if useful work needs the extra capacity.",
                detail: "Within 24 hours")
        }
        if resets.isEmpty {
            return UsageNudge(
                tier: .noResets, title: "No limit resets available", message: "Keep an eye on the limits.", detail: weeklyLeft)
        }
        if let fiveHour, fiveHour <= 12, weekly >= 25, let wait = seconds(report.fiveHour) {
            if wait <= 90 * 60 || fiveHourResets == 0 {
                return UsageNudge(
                    tier: .waitFiveHour, title: "Wait for the 5-hour limit",
                    message: fiveHourResets == 0
                        ? "No 5-hour reset is available. Pace the work until it refills." : "It refills soon. Keep your limit reset.",
                    detail: timing(report.fiveHour))
            }
            return UsageNudge(
                tier: .deadline, title: "Use a reset only for a deadline",
                message: "If this work has a real deadline, use a limit reset in Claude. Otherwise wait.",
                detail: timing(report.fiveHour))
        }
        if let weeklySeconds = seconds(report.sevenDay) {
            let days = Double(weeklySeconds) / 86_400
            if weeklyResets >= 2, weekly <= 15, days >= 4 {
                return UsageNudge(
                    tier: .spend, title: "Keep working",
                    message: "You have \(weeklyResets) resets for the weekly limit and it refills days away. Use one if Claude stops useful work.",
                    detail: weeklyLeft)
            }
            if weekly <= 20, days >= 2 {
                return weeklyResets > 0
                    ? UsageNudge(
                        tier: .useIfBlocked, title: "Use a reset only if blocked",
                        message: "If Claude stops useful work, use a limit reset that restores the weekly limit. Otherwise keep it.",
                        detail: timing(report.sevenDay))
                    : UsageNudge(
                        tier: .noResets, title: "Weekly capacity is low",
                        message: "None of your resets restore the weekly limit. Pace the work until it refills.",
                        detail: timing(report.sevenDay))
            }
        }
        if let fable, fable.left <= 15 {
            return fableResets > 0
                ? UsageNudge(
                    tier: .useIfBlocked, title: fable.left <= 0 ? "Fable limit reached" : "Fable capacity is low",
                    message: "Use a Fable reset in Claude if you need Fable now. Other models still use the weekly limit.",
                    detail: available(fableResets))
                : UsageNudge(
                    tier: .noResets, title: fable.left <= 0 ? "Fable limit reached" : "Fable capacity is low",
                    message: "No Fable reset is available. Other models still use the weekly limit.",
                    detail: timing(fable.window))
        }
        guard let weeklySeconds = seconds(report.sevenDay) else {
            return UsageNudge(
                tier: .steady, title: "Reset timing unclear",
                message: "Claude did not return the weekly reset time. Use a limit reset only if work is blocked.", detail: weeklyLeft)
        }
        let days = Double(weeklySeconds) / 86_400
        if weeklyResets > 0, (weekly >= 35 && days <= 3) || (weekly >= 25 && days <= 2) {
            return UsageNudge(
                tier: .hold, title: "Keep your weekly reset",
                message: "The weekly limit refills soon and capacity is not tight.", detail: weeklyLeft)
        }
        return UsageNudge(
            tier: .steady, title: "Keep working", message: "Current capacity looks workable. Check again before a large run.",
            detail: weeklyLeft)
    }
}
