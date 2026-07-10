import Foundation

/// App Server `account/rateLimits/read` 响应的兼容解码模型。
/// 同时接受 camelCase 和历史 snake_case 字段，避免客户端升级时直接失效。
public struct RateLimitsResponse: Decodable, Sendable {
    public let rateLimits: RateLimitSnapshot
    public let rateLimitsByLimitId: [String: RateLimitSnapshot]?
    public let rateLimitResetCredits: RateLimitResetCreditsPayload?

    private enum CodingKeys: String, CodingKey {
        case rateLimits
        case rate_limits
        case rateLimitsByLimitId
        case rate_limits_by_limit_id
        case rateLimitResetCredits
        case rate_limit_reset_credits
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(RateLimitSnapshot.self, forKey: .rateLimits) {
            rateLimits = value
        } else if let value = try container.decodeIfPresent(RateLimitSnapshot.self, forKey: .rate_limits) {
            rateLimits = value
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.rateLimits,
                .init(codingPath: decoder.codingPath, debugDescription: "Missing rate limits payload")
            )
        }

        rateLimitsByLimitId = try container.decodeIfPresent(
            [String: RateLimitSnapshot].self,
            forKey: .rateLimitsByLimitId
        ) ?? container.decodeIfPresent(
            [String: RateLimitSnapshot].self,
            forKey: .rate_limits_by_limit_id
        )
        rateLimitResetCredits = try container.decodeIfPresent(
            RateLimitResetCreditsPayload.self,
            forKey: .rateLimitResetCredits
        ) ?? container.decodeIfPresent(
            RateLimitResetCreditsPayload.self,
            forKey: .rate_limit_reset_credits
        )
    }
}

public struct RateLimitResetCreditsPayload: Decodable, Sendable {
    public let availableCount: Int
    public let credits: [RateLimitResetCreditPayload]

    private enum CodingKeys: String, CodingKey {
        case availableCount
        case available_count
        case credits
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Int.self, forKey: .availableCount) {
            availableCount = value
        } else if let value = try container.decodeIfPresent(Int.self, forKey: .available_count) {
            availableCount = value
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.availableCount,
                .init(codingPath: decoder.codingPath, debugDescription: "Missing reset credit count")
            )
        }
        credits = try container.decodeIfPresent([RateLimitResetCreditPayload].self, forKey: .credits) ?? []
    }
}

/// App Server 可能附带每张重置券的展示明细。时间既兼容 Unix 秒，也兼容未来协议的 ISO 8601 字符串。
public struct RateLimitResetCreditPayload: Decodable, Sendable {
    public let status: String?
    public let title: String?
    public let grantedAt: Date?
    public let expiresAt: Date?

    private enum CodingKeys: String, CodingKey {
        case status
        case title
        case grantedAt
        case granted_at
        case expiresAt
        case expires_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        grantedAt = Self.decodeTimestamp(
            from: container,
            keys: [.grantedAt, .granted_at]
        )
        expiresAt = Self.decodeTimestamp(
            from: container,
            keys: [.expiresAt, .expires_at]
        )
    }

    private static func decodeTimestamp(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) -> Date? {
        for key in keys {
            if let seconds = try? container.decode(Int64.self, forKey: key) {
                return Date(timeIntervalSince1970: TimeInterval(seconds))
            }
            if let seconds = try? container.decode(Double.self, forKey: key) {
                return Date(timeIntervalSince1970: seconds)
            }
            if let text = try? container.decode(String.self, forKey: key) {
                if let seconds = TimeInterval(text) {
                    return Date(timeIntervalSince1970: seconds)
                }
                if let date = ISO8601DateFormatter().date(from: text) {
                    return date
                }
            }
        }
        return nil
    }
}

public struct RateLimitSnapshot: Decodable, Sendable {
    public let limitId: String?
    public let planType: String?
    public let primary: RateLimitWindowPayload?
    public let secondary: RateLimitWindowPayload?

    private enum CodingKeys: String, CodingKey {
        case limitId
        case limit_id
        case planType
        case plan_type
        case primary
        case secondary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        limitId = try container.decodeIfPresent(String.self, forKey: .limitId)
            ?? container.decodeIfPresent(String.self, forKey: .limit_id)
        planType = try container.decodeIfPresent(String.self, forKey: .planType)
            ?? container.decodeIfPresent(String.self, forKey: .plan_type)
        primary = try container.decodeIfPresent(RateLimitWindowPayload.self, forKey: .primary)
        secondary = try container.decodeIfPresent(RateLimitWindowPayload.self, forKey: .secondary)
    }
}

public struct RateLimitWindowPayload: Decodable, Sendable {
    public let usedPercent: Int
    public let windowDurationMins: Int?
    public let resetsAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case usedPercent
        case used_percent
        case windowDurationMins
        case window_duration_mins
        case windowMinutes
        case window_minutes
        case resetsAt
        case resets_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Int.self, forKey: .usedPercent) {
            usedPercent = value
        } else if let value = try container.decodeIfPresent(Int.self, forKey: .used_percent) {
            usedPercent = value
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.usedPercent,
                .init(codingPath: decoder.codingPath, debugDescription: "Missing used percentage")
            )
        }

        windowDurationMins = try container.decodeIfPresent(Int.self, forKey: .windowDurationMins)
            ?? container.decodeIfPresent(Int.self, forKey: .window_duration_mins)
            ?? container.decodeIfPresent(Int.self, forKey: .windowMinutes)
            ?? container.decodeIfPresent(Int.self, forKey: .window_minutes)
        resetsAt = try container.decodeIfPresent(Int64.self, forKey: .resetsAt)
            ?? container.decodeIfPresent(Int64.self, forKey: .resets_at)
    }
}

/// 将服务端“已用比例 + 时长”变成稳定的展示模型。
public enum RateLimitMapper {
    private static let fiveHourMinutes = 5 * 60
    private static let weeklyMinutes = 7 * 24 * 60

    public static func makeSnapshot(
        from response: RateLimitsResponse,
        fetchedAt: Date = .now
    ) -> UsageSnapshot {
        // 多 bucket 响应优先选择 Codex；没有时退回兼容字段。
        let source = response.rateLimitsByLimitId?["codex"] ?? response.rateLimits
        let rawWindows = [source.primary, source.secondary].compactMap { $0 }

        let windows = rawWindows.enumerated()
            .map { index, payload in
                UsageWindow(
                    kind: classify(duration: payload.windowDurationMins, fallbackIndex: index),
                    durationMinutes: payload.windowDurationMins,
                    usedPercent: payload.usedPercent,
                    resetsAt: payload.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                )
            }
            .sorted(by: sortWindows)

        let resetCredits = (response.rateLimitResetCredits?.credits ?? [])
            .map {
                UsageResetCredit(
                    status: $0.status,
                    title: $0.title,
                    grantedAt: $0.grantedAt,
                    expiresAt: $0.expiresAt
                )
            }
            .filter(\.isAvailable)
            .sorted { lhs, rhs in
                (lhs.expiresAt ?? .distantFuture) < (rhs.expiresAt ?? .distantFuture)
            }

        return UsageSnapshot(
            planType: source.planType ?? response.rateLimits.planType,
            windows: windows,
            resetCreditsAvailable: response.rateLimitResetCredits?.availableCount,
            resetCredits: resetCredits,
            fetchedAt: fetchedAt
        )
    }

    private static func classify(duration: Int?, fallbackIndex: Int) -> UsageWindowKind {
        guard let duration else {
            // 仅在服务端遗漏时长时兼容历史 primary / secondary 语义。
            return fallbackIndex == 0 ? .fiveHours : .weekly
        }

        if abs(duration - fiveHourMinutes) <= 60 {
            return .fiveHours
        }
        if abs(duration - weeklyMinutes) <= 60 {
            return .weekly
        }
        return .custom
    }

    private static func sortWindows(_ lhs: UsageWindow, _ rhs: UsageWindow) -> Bool {
        func order(for kind: UsageWindowKind) -> Int {
            switch kind {
            case .fiveHours: 0
            case .weekly: 1
            case .custom: 2
            }
        }

        let lhsOrder = order(for: lhs.kind)
        let rhsOrder = order(for: rhs.kind)
        if lhsOrder != rhsOrder {
            return lhsOrder < rhsOrder
        }
        return (lhs.durationMinutes ?? .max) < (rhs.durationMinutes ?? .max)
    }
}
