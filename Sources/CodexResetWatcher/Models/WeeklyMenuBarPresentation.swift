import ClaudeUsageCore
import Foundation

@MainActor
struct WeeklyMenuBarPresentation {
    static let percentageOnlyKey = "menuBarPercentageOnly"

    let provider: String
    let percentage: String
    let resetCue: String
    let help: String

    var title: String { "\(percentage) | \(resetCue)" }

    func label(percentageOnly: Bool) -> String {
        percentageOnly ? percentage : "\(provider) \(title)"
    }

    static func codex(
        windows: [UsageLimitDisplay], capturedAt: Date?, hasError: Bool, now: Date, isBlocked: Bool = false
    ) -> Self {
        let old = UsageFreshness.isOld(capturedAt: capturedAt, hasError: hasError, now: now)
        let block = isBlocked ? (old ? "Codex was blocked at the last check. " : "Codex is blocked. ") : ""
        guard let weekly = windows.first(where: { $0.kind == .weekly }),
            let remaining = weekly.remainingPercent
        else {
            return Self(provider: "Codex", percentage: "--%", resetCue: "week", help: block + "Codex weekly usage is unavailable.")
        }
        if weekly.window.hasExpired(at: now) {
            return Self(
                provider: "Codex", percentage: "--%", resetCue: "updating",
                help: block + "Codex weekly reset time has passed. Awaiting updated usage.")
        }
        let reset =
            weekly.window.resetDate
            ?? weekly.window.resetAfterSeconds.map { now.addingTimeInterval(TimeInterval($0)) }
        let cue = reset.map { DateFormatting.weekdayName($0) } ?? "week"
        let timing = reset.map { "Resets \(DateFormatting.weekdayCompact($0))." } ?? "Reset time unavailable."
        return Self(
            provider: "Codex", percentage: "\(remaining)%\(old ? "*" : "")", resetCue: cue,
            help: block + "Codex weekly: \(remaining)% remaining. \(timing) \(DateFormatting.usageUpdated(capturedAt, old: old))"
                + (old ? " * Last reported; this reading is old or the latest check failed." : ""))
    }

    static func claude(report: ClaudeUsageReport?, hasError: Bool, now: Date) -> Self {
        guard let window = report?.sevenDay, let remaining = window.remainingPercentage else {
            return Self(
                provider: "Claude", percentage: "--%", resetCue: "week",
                help: "Claude weekly usage is unavailable. Open the dashboard for connection and report details.")
        }
        if window.hasExpired(at: now) {
            return Self(
                provider: "Claude", percentage: "--%", resetCue: "updating",
                help: "Claude weekly reset time has passed. Awaiting updated usage from the selected source.")
        }
        let old = hasError || report?.isOld(at: now) == true
        let percent = Int(remaining.rounded(.down))
        let reset = window.resetDate.map { DateFormatting.weekdayName($0) } ?? "week"
        let timing = window.resetDate.map { "Resets \(DateFormatting.weekdayCompact($0))." } ?? "Reset time unavailable."
        let receipt = report.map { "Received \(DateFormatting.weekdayCompact($0.receiptDate))." } ?? ""
        return Self(
            provider: "Claude", percentage: "\(percent)%\(old ? "*" : "")", resetCue: reset,
            help:
                "Claude weekly: \(percent)% remaining. \(timing) \(receipt)\(old ? " * Last reported; this reading is old or the latest check failed." : "")"
        )
    }
}

enum UsageFreshness {
    static func isOld(capturedAt: Date?, hasError: Bool, now: Date) -> Bool {
        guard let capturedAt else { return true }
        // One minute past the 5-minute poll, so a reading is not flagged old while its next refresh is in flight.
        return hasError || now.timeIntervalSince(capturedAt) >= 360
    }
}
