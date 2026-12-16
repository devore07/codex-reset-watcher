import Foundation

enum LiveAccountState: Equatable, Sendable {
    case loading
    case live
    case partial
    case signedOut
    case failed
    case cached
}

enum ResetCountState: Equatable, Sendable {
    case loading
    case known(Int)
    case unavailable

    var count: Int? {
        guard case let .known(count) = self else {
            return nil
        }
        return count
    }

    var isKnown: Bool {
        count != nil
    }
}

struct AccountSidebarRow: Identifiable, Equatable {
    let selection: AccountSelection
    let label: String
    let detail: String
    let systemImage: String
    let isStale: Bool

    var id: String {
        selection.id
    }
}

struct AccountDetailState: Identifiable {
    let selection: AccountSelection
    let snapshotID: AccountSnapshotID?
    let accountLabel: String
    let planLabel: String
    let statusTitle: String
    let statusDetail: String
    let lastChecked: Date?
    let availableCount: Int
    let resetCountState: ResetCountState
    let liveState: LiveAccountState
    let staleSnapshotCount: Int
    let credits: [ResetCreditDisplay]
    let usageWindows: [UsageLimitDisplay]
    let nudge: UsageNudge
    let errorMessages: [String]
    let isActive: Bool
    let isCached: Bool
    let isStale: Bool
    let isRefreshing: Bool
    let canRefresh: Bool
    let canForget: Bool
    let refreshActionTitle: String
    var usageCapturedAt: Date? = nil
    var usageHasError: Bool = false
    var isBlocked: Bool = false

    func isUsageOld(at now: Date) -> Bool {
        !isCached && UsageFreshness.isOld(capturedAt: usageCapturedAt, hasError: usageHasError, now: now)
    }

    var id: String {
        selection.id
    }

    var totalResetCount: Int {
        resetCountState.count ?? min(credits.count, ResetCreditsResponse.maximumDisplayCount)
    }

    /// One row per banked reset; `credit` is nil when Codex reports more resets than expiry dates.
    func resetRows(limit: Int = .max) -> [ResetRow] {
        // Older snapshots can contain more sorted dates than the display cap.
        let detailCount = min(credits.count, ResetCreditsResponse.maximumDisplayCount)
        return (0..<min(limit, totalResetCount)).map { index in
            ResetRow(ordinal: index + 1, credit: detailCount <= totalResetCount && index < detailCount ? credits[index] : nil)
        }
    }
}

struct ResetRow: Identifiable, Equatable {
    /// How many reset rows the menu layouts show before offering the full list.
    static let menuLimit = 4

    let ordinal: Int
    let credit: ResetCreditDisplay?

    var id: String {
        credit?.id ?? "missing-\(ordinal)"
    }
}
