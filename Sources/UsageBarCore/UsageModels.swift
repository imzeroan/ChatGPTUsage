import Foundation

/// 可展示的额度窗口类型。未知窗口会以 custom 保留，避免协议扩展时丢失数据。
public enum UsageWindowKind: String, Codable, Sendable, Hashable {
    case fiveHours
    case weekly
    case custom
}

/// 单个额度窗口的最小展示数据。
public struct UsageWindow: Codable, Sendable, Hashable, Identifiable {
    public let kind: UsageWindowKind
    public let durationMinutes: Int?
    public let usedPercent: Int
    public let resetsAt: Date?

    public init(
        kind: UsageWindowKind,
        durationMinutes: Int?,
        usedPercent: Int,
        resetsAt: Date?
    ) {
        self.kind = kind
        self.durationMinutes = durationMinutes
        self.usedPercent = min(max(usedPercent, 0), 100)
        self.resetsAt = resetsAt
    }

    public var id: String {
        "\(kind.rawValue)-\(durationMinutes ?? -1)"
    }

    public var remainingPercent: Int {
        100 - usedPercent
    }
}

/// 一张尚可使用的额度重置券。仅保留用于展示的状态、名称和时间，不包含服务端券 ID。
public struct UsageResetCredit: Codable, Sendable, Hashable, Identifiable {
    public let status: String?
    public let title: String?
    public let grantedAt: Date?
    public let expiresAt: Date?

    public init(
        status: String?,
        title: String?,
        grantedAt: Date?,
        expiresAt: Date?
    ) {
        self.status = status
        self.title = title
        self.grantedAt = grantedAt
        self.expiresAt = expiresAt
    }

    /// App Server 不要求客户端持有券 ID；以展示字段构造稳定标识即可。
    public var id: String {
        "\(status ?? "unknown")-\(title ?? "reset")-\(grantedAt?.timeIntervalSince1970 ?? 0)-\(expiresAt?.timeIntervalSince1970 ?? 0)"
    }

    public var isAvailable: Bool {
        status?.lowercased() == "available"
    }
}

/// 脱敏后的账户额度快照。它不包含令牌、账户标识或原始服务端响应。
public struct UsageSnapshot: Codable, Sendable, Hashable {
    public let planType: String?
    public let windows: [UsageWindow]
    public let resetCreditsAvailable: Int?
    public let resetCredits: [UsageResetCredit]
    public let fetchedAt: Date

    public init(
        planType: String?,
        windows: [UsageWindow],
        resetCreditsAvailable: Int? = nil,
        resetCredits: [UsageResetCredit] = [],
        fetchedAt: Date
    ) {
        self.planType = planType
        self.windows = windows
        self.resetCreditsAvailable = resetCreditsAvailable
        self.resetCredits = resetCredits
        self.fetchedAt = fetchedAt
    }

    public func window(for kind: UsageWindowKind) -> UsageWindow? {
        windows.first { $0.kind == kind }
    }
}

/// 面向 UI 的可理解错误，不暴露底层服务端响应或认证信息。
public enum UsageProviderError: Error, LocalizedError, Sendable, Equatable {
    case codexNotFound
    case launchFailed
    case protocolMismatch
    case requestTimedOut
    case notSignedIn
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .codexNotFound:
            "未找到 Codex。请安装或打开 ChatGPT，并在设置中选择 Codex 可执行文件。"
        case .launchFailed:
            "无法启动本机 Codex 服务。"
        case .protocolMismatch:
            "当前 ChatGPT/Codex 版本不支持读取 Usage，请更新后重试。"
        case .requestTimedOut:
            "读取 Usage 超时，请稍后重试。"
        case .notSignedIn:
            "未检测到 ChatGPT 登录状态，请先在 ChatGPT 或 Codex 中登录。"
        case let .unavailable(message):
            message
        }
    }
}
