import Foundation

/// A derived, memory-only view of one Claude limit-reset grant. Grant IDs and labels are never kept.
struct ClaudeLimitReset: Equatable, Sendable {
    enum Kind: String, Sendable {
        case fiveHour = "5-hour"
        case weekly = "Weekly"
        case full = "Full"
        case fable = "Fable"
        case other = "Limit"
    }
    let kind: Kind
    let count: Int
    let expiresAt: Date?

    /// Returns nil when availability is unknown. An empty list means Claude confirmed there are none.
    static func decode(_ data: Data) -> [Self]? {
        struct Envelope: Decodable {
            let status: Status
            enum CodingKeys: String, CodingKey { case status = "cedar_ember" }
        }
        struct Status: Decodable {
            let eligible: Bool
            let ineligibleReason: String?
            let grants: [Grant]?
            enum CodingKeys: String, CodingKey {
                case eligible, grants
                case ineligibleReason = "ineligible_reason"
            }
        }
        struct Grant: Decodable {
            let left: Int
            let endsAt: String?
            let clears: [String]
            let paused: Bool?
            let givesBackWeekly: Bool?
            enum CodingKeys: String, CodingKey {
                case clears, paused
                case left = "resets_left"
                case endsAt = "ends_at"
                case givesBackWeekly = "gives_back_weekly"
            }
        }
        guard let status = try? JSONDecoder().decode(Envelope.self, from: data).status else { return nil }
        guard status.eligible else { return status.ineligibleReason == "no_grant" ? [] : nil }
        guard let grants = status.grants, grants.count <= 100, grants.allSatisfy({ (0...100).contains($0.left) }) else { return nil }
        return grants.filter { $0.left > 0 && $0.paused != true }.map { grant in
            let clears = Set(grant.clears)
            let kind: Kind
            if grant.givesBackWeekly == true || (clears.contains("seven_day_overage_included") && !clears.contains("seven_day")) {
                kind = .fable
            } else if clears.contains("seven_day") {
                kind = clears.contains("five_hour") ? .full : .weekly
            } else {
                kind = clears.contains("five_hour") ? .fiveHour : .other
            }
            return Self(kind: kind, count: grant.left, expiresAt: grant.endsAt.flatMap(ClaudeDesktopClient.date(from:)))
        }
        // Identical grants share one row.
        .reduce(into: [Self]()) { rows, reset in
            if let index = rows.firstIndex(where: { $0.kind == reset.kind && $0.expiresAt == reset.expiresAt }) {
                rows[index] = Self(kind: reset.kind, count: rows[index].count + reset.count, expiresAt: reset.expiresAt)
            } else {
                rows.append(reset)
            }
        }
        .sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }
}
