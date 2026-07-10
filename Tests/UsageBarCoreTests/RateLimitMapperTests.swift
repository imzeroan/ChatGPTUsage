import Foundation
import Testing
@testable import UsageBarCore

struct RateLimitMapperTests {
    @Test("按窗口时长识别 5 小时和周额度")
    func mapsStandardWindows() throws {
        let response = try decode(
            """
            {
              "rateLimits": {
                "planType": "pro",
                "primary": {
                  "usedPercent": 23,
                  "windowDurationMins": 300,
                  "resetsAt": 1800000000
                },
                "secondary": {
                  "usedPercent": 61,
                  "windowDurationMins": 10080,
                  "resetsAt": 1800100000
                }
              },
              "rateLimitResetCredits": {
                "availableCount": 3,
                "credits": [
                  {
                    "status": "available",
                    "title": "Full reset (Weekly + 5 hr)",
                    "grantedAt": 1800200000,
                    "expiresAt": 1800300000
                  },
                  {
                    "status": "consumed",
                    "title": "Full reset (Weekly + 5 hr)",
                    "grantedAt": 1790000000,
                    "expiresAt": 1790100000
                  }
                ]
              }
            }
            """
        )

        let snapshot = RateLimitMapper.makeSnapshot(
            from: response,
            fetchedAt: Date(timeIntervalSince1970: 1700000000)
        )

        #expect(snapshot.planType == "pro")
        #expect(snapshot.window(for: .fiveHours)?.remainingPercent == 77)
        #expect(snapshot.window(for: .weekly)?.remainingPercent == 39)
        #expect(snapshot.windows.map(\.kind) == [.fiveHours, .weekly])
        #expect(snapshot.resetCreditsAvailable == 3)
        #expect(snapshot.resetCredits.count == 1)
        #expect(snapshot.resetCredits.first?.title == "Full reset (Weekly + 5 hr)")
        #expect(snapshot.resetCredits.first?.expiresAt == Date(timeIntervalSince1970: 1800300000))
    }

    @Test("优先使用 codex bucket，并兼容 snake_case 字段")
    func prefersCodexBucket() throws {
        let response = try decode(
            """
            {
              "rate_limits": {
                "plan_type": "plus",
                "primary": { "used_percent": 99, "window_minutes": 300 }
              },
              "rate_limits_by_limit_id": {
                "codex": {
                  "plan_type": "pro",
                  "primary": { "used_percent": 50, "window_minutes": 300 },
                  "secondary": { "used_percent": 10, "window_minutes": 10080 }
                }
              }
            }
            """
        )

        let snapshot = RateLimitMapper.makeSnapshot(from: response)

        #expect(snapshot.planType == "pro")
        #expect(snapshot.window(for: .fiveHours)?.remainingPercent == 50)
        #expect(snapshot.window(for: .weekly)?.remainingPercent == 90)
    }

    @Test("未知时长保留为自定义窗口")
    func preservesUnknownWindow() throws {
        let response = try decode(
            """
            {
              "rateLimits": {
                "primary": { "usedPercent": 101, "windowDurationMins": 1440 },
                "secondary": { "usedPercent": -4, "windowDurationMins": 300 }
              }
            }
            """
        )

        let snapshot = RateLimitMapper.makeSnapshot(from: response)

        #expect(snapshot.window(for: .fiveHours)?.remainingPercent == 100)
        #expect(snapshot.windows.first(where: { $0.kind == .custom })?.remainingPercent == 0)
    }

    private func decode(_ source: String) throws -> RateLimitsResponse {
        try JSONDecoder().decode(RateLimitsResponse.self, from: Data(source.utf8))
    }
}
