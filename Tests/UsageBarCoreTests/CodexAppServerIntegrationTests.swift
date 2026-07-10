import Foundation
import Testing
@testable import UsageBarCore

struct CodexAppServerIntegrationTests {
    @Test(
        "可通过本机已登录的 Codex 读取 Usage 快照",
        .enabled(if: ProcessInfo.processInfo.environment["USAGEBAR_LIVE_USAGE_TEST"] == "1")
    )
    @MainActor
    func readsLiveUsageWithoutExposingCredentials() async throws {
        let executable = try CodexExecutableLocator.locate()
        let client = CodexAppServerClient(executableURL: executable)
        defer { client.stop() }

        let response = try await client.fetchRateLimits()
        let snapshot = RateLimitMapper.makeSnapshot(from: response)

        #expect(snapshot.windows.contains { $0.kind == .fiveHours })
        #expect(snapshot.windows.contains { $0.kind == .weekly })
    }
}
