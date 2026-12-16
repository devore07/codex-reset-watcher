import Foundation

struct ResetCreditsResponse: Decodable, Sendable, CodexSemanticallyValidResponse {
    static let maximumDisplayCount = 20

    let credits: [ResetCredit]
    let availableCount: Int
    let hasRecognizedPayload: Bool
    let hasConflictingDetails: Bool

    private enum CodingKeys: String, CodingKey {
        case credits
        case availableCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try? container.decode([FailableDecodable<ResetCredit>].self, forKey: .credits)
        let decoded = rows?.compactMap(\.value) ?? []
        let available = decoded.filter(\.isAvailable).count
        let reportedCount = container.decodeFlexibleIntIfPresent(forKey: .availableCount).flatMap { $0 >= 0 ? $0 : nil }
        // Only an actual empty list or entirely understood inactive rows can imply zero.
        let knownEmpty =
            rows?.count == decoded.count
            && decoded.allSatisfy {
                ["redeemed", "expired", "used"].contains($0.status.lowercased())
            }
        hasRecognizedPayload = reportedCount != nil || available > 0 || knownEmpty
        // Compare actual counts before applying the presentation cap.
        hasConflictingDetails = reportedCount.map { available > $0 } ?? false
        availableCount = min(reportedCount ?? available, Self.maximumDisplayCount)
        credits = hasConflictingDetails ? decoded.filter { !$0.isAvailable } : decoded
    }
}

struct ResetCredit: Decodable, Identifiable, Sendable {
    let id: String
    let resetType: String
    let status: String
    let grantedAt: String?
    let expiresAt: String?
    let redeemStartedAt: String?
    let redeemedAt: String?
    let title: String?
    let description: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case resetType
        case status
        case grantedAt
        case expiresAt
        case redeemStartedAt
        case redeemedAt
        case title
        case description
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleStringIfPresent(forKey: .id) ?? ""
        resetType = try container.decodeFlexibleStringIfPresent(forKey: .resetType) ?? "unknown"
        status = try container.decodeFlexibleStringIfPresent(forKey: .status) ?? "unknown"
        grantedAt = try container.decodeFlexibleStringIfPresent(forKey: .grantedAt)
        expiresAt = try container.decodeFlexibleStringIfPresent(forKey: .expiresAt)
        redeemStartedAt = try container.decodeFlexibleStringIfPresent(forKey: .redeemStartedAt)
        redeemedAt = try container.decodeFlexibleStringIfPresent(forKey: .redeemedAt)
        title = try container.decodeFlexibleStringIfPresent(forKey: .title)
        description = try container.decodeFlexibleStringIfPresent(forKey: .description)
    }

    var isAvailable: Bool {
        status.caseInsensitiveCompare("available") == .orderedSame
    }
}

func normalizedResetCreditCount(_ value: Int?) -> Int? {
    guard let value, value >= 0 else {
        return nil
    }
    return min(value, ResetCreditsResponse.maximumDisplayCount)
}

private struct FailableDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleStringIfPresent(forKey key: Key) throws -> String? {
        guard contains(key) else {
            return nil
        }
        if try decodeNil(forKey: key) {
            return nil
        }
        if let value = try? decode(String.self, forKey: key) {
            return value
        }
        if let value = try? decode(Int.self, forKey: key) {
            return String(value)
        }
        return nil
    }
}
