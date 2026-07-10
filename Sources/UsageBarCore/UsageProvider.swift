import Foundation

@MainActor
public protocol UsageProviding: AnyObject {
    func fetchUsage() async throws -> UsageSnapshot
    func stop()
}

/// 默认 Provider：复用本机 Codex 的认证、刷新和额度读取能力。
@MainActor
public final class CodexUsageProvider: UsageProviding {
    private let customPath: @MainActor () -> String?
    private var client: CodexAppServerClient?

    public var onUsageChanged: (@MainActor () -> Void)? {
        didSet {
            client?.onRateLimitsUpdated = onUsageChanged
        }
    }

    public init(customPath: @escaping @MainActor () -> String?) {
        self.customPath = customPath
    }

    public func fetchUsage() async throws -> UsageSnapshot {
        let executableURL = try CodexExecutableLocator.locate(customPath: customPath())
        if client?.executableURL != executableURL {
            client?.stop()
            let newClient = CodexAppServerClient(executableURL: executableURL)
            newClient.onRateLimitsUpdated = onUsageChanged
            client = newClient
        }

        guard let client else {
            throw UsageProviderError.launchFailed
        }

        let response = try await client.fetchRateLimits()
        return RateLimitMapper.makeSnapshot(from: response)
    }

    public func stop() {
        client?.stop()
        client = nil
    }
}
