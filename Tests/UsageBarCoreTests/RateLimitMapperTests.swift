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

struct DailyTokenUsageReaderTests {
    @Test("按本机自然日汇总累计 Token 计数的增量")
    func summarizesCurrentDayWithoutDoubleCountingCumulativeValues() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                tokenRecord(
                    timestamp: "2026-07-09T15:59:00.000Z",
                    input: 100,
                    cachedInput: 20,
                    output: 10,
                    reasoningOutput: 4,
                    total: 110
                ),
                tokenRecord(
                    timestamp: "2026-07-09T16:01:00.000Z",
                    input: 160,
                    cachedInput: 50,
                    output: 20,
                    reasoningOutput: 8,
                    total: 180
                ),
                tokenRecord(
                    timestamp: "2026-07-09T16:02:00.000Z",
                    input: 200,
                    cachedInput: 60,
                    output: 30,
                    reasoningOutput: 12,
                    total: 230
                ),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        #expect(result.foundTodayRecord)
        #expect(result.report.usage.inputTokens == 100)
        #expect(result.report.usage.cachedInputTokens == 40)
        #expect(result.report.usage.outputTokens == 20)
        #expect(result.report.usage.reasoningOutputTokens == 8)
        #expect(result.report.usage.totalTokens == 120)
    }

    @Test("累计计数回退时不产生负数")
    func ignoresNegativeDeltas() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                tokenRecord(
                    timestamp: "2026-07-10T01:00:00.000Z",
                    input: 100,
                    cachedInput: 20,
                    output: 10,
                    reasoningOutput: 4,
                    total: 110
                ),
                tokenRecord(
                    timestamp: "2026-07-10T02:00:00.000Z",
                    input: 30,
                    cachedInput: 5,
                    output: 3,
                    reasoningOutput: 1,
                    total: 33
                ),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        #expect(result.report.usage.inputTokens == 100)
        #expect(result.report.usage.totalTokens == 110)
    }

    @Test("按 turn_context 中的模型归类 Token 增量")
    func attributesTokenUsageToModels() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                turnContextRecord(timestamp: "2026-07-09T15:59:00.000Z", model: "gpt-5.6-sol"),
                tokenRecord(
                    timestamp: "2026-07-09T15:59:30.000Z",
                    input: 100,
                    cachedInput: 20,
                    output: 10,
                    reasoningOutput: 4,
                    total: 110
                ),
                tokenRecord(
                    timestamp: "2026-07-09T16:01:00.000Z",
                    input: 200,
                    cachedInput: 60,
                    output: 20,
                    reasoningOutput: 8,
                    total: 220
                ),
                turnContextRecord(timestamp: "2026-07-09T16:02:00.000Z", model: "new-model"),
                tokenRecord(
                    timestamp: "2026-07-09T16:03:00.000Z",
                    input: 250,
                    cachedInput: 70,
                    output: 30,
                    reasoningOutput: 12,
                    total: 280
                ),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        let usages = Dictionary(uniqueKeysWithValues: result.report.modelUsages.map { ($0.model, $0.usage) })
        #expect(usages["gpt-5.6-sol"]?.totalTokens == 110)
        #expect(usages["new-model"]?.totalTokens == 60)
    }

    @Test("完整 GPT-5.5 和 GPT-5.6 美元费率表")
    func mapsAllSupportedDollarRates() {
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6") == TokenDollarRate(input: 5, cachedInput: 0.5, output: 30))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-sol") == TokenDollarRate(input: 5, cachedInput: 0.5, output: 30))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-terra") == TokenDollarRate(input: 2.5, cachedInput: 0.25, output: 15))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-luna") == TokenDollarRate(input: 1, cachedInput: 0.1, output: 6))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.5") == TokenDollarRate(input: 5, cachedInput: 0.5, output: 30))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.5-cyber") == TokenDollarRate(input: 20, cachedInput: 2, output: 120))
        #expect(TokenDollarRateCard.rate(for: "codex-auto-review") == TokenDollarRate(input: 1.75, cachedInput: 0.175, output: 14))
    }

    @Test("Codex 自动审查不作为未定价模型")
    func pricesCodexAutoReview() {
        let report = DailyTokenUsageReport(
            usage: DailyTokenUsage(totalTokens: 1_000_000),
            modelUsages: [
                ModelTokenUsage(
                    model: "codex-auto-review",
                    usage: DailyTokenUsage(inputTokens: 1_000_000, totalTokens: 1_000_000)
                ),
            ]
        )

        let estimate = TokenDollarRateCard.estimate(for: report)

        #expect(estimate.dollars == 1.75)
        #expect(!estimate.hasUnknownPricing)
    }

    @Test("未知模型不计入美元估算并提供告警信息")
    func reportsUnpricedModels() {
        let report = DailyTokenUsageReport(
            usage: DailyTokenUsage(totalTokens: 1_100_030),
            modelUsages: [
                ModelTokenUsage(
                    model: "gpt-5.6-sol",
                    usage: DailyTokenUsage(
                        inputTokens: 1_000_000,
                        cachedInputTokens: 200_000,
                        outputTokens: 100_000,
                        totalTokens: 1_100_000
                    )
                ),
                ModelTokenUsage(
                    model: "new-model",
                    usage: DailyTokenUsage(totalTokens: 30)
                ),
            ]
        )

        let estimate = TokenDollarRateCard.estimate(for: report)

        #expect(estimate.dollars == 7.1)
        #expect(estimate.unknownModels == ["new-model"])
        #expect(estimate.unknownTokenCount == 30)
        #expect(estimate.hasUnknownPricing)
    }

    private func tokenRecord(
        timestamp: String,
        input: Int,
        cachedInput: Int,
        output: Int,
        reasoningOutput: Int,
        total: Int
    ) -> String {
        """
        {"timestamp":"\(timestamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\(input),"cached_input_tokens":\(cachedInput),"output_tokens":\(output),"reasoning_output_tokens":\(reasoningOutput),"total_tokens":\(total)}}}}
        """
    }

    private func turnContextRecord(timestamp: String, model: String) -> String {
        """
        {"timestamp":"\(timestamp)","type":"turn_context","payload":{"model":"\(model)"}}
        """
    }
}
