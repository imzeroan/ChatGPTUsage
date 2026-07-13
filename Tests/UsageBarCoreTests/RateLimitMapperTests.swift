import Foundation
import SQLite3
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
    @Test("CODEX_HOME 同时提供活动和归档会话目录")
    func readsActiveAndArchivedSessionsFromCodexHome() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let now = try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z"))
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessions = root.appendingPathComponent("sessions", isDirectory: true)
        let archived = root.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archived, withIntermediateDirectories: true)
        try writeSession(
            to: sessions.appendingPathComponent("active.jsonl"),
            line: tokenRecordWithLast(timestamp: "2026-07-10T01:00:00.000Z", input: 100, output: 10),
            modifiedAt: now
        )
        try writeSession(
            to: archived.appendingPathComponent("archived.jsonl"),
            line: tokenRecordWithLast(timestamp: "2026-07-10T02:00:00.000Z", input: 50, output: 5),
            modifiedAt: now
        )

        let report = DailyTokenUsageReader.readToday(
            now: now,
            calendar: calendar,
            environment: ["CODEX_HOME": "  \(root.path)  "]
        )

        #expect(report?.usage.inputTokens == 150)
        #expect(report?.usage.outputTokens == 15)
        #expect(report?.usage.totalTokens == 165)
    }

    @Test("Codex 数据路径统一派生会话与 Priority 数据库")
    func resolvesCodexDataPaths() {
        let paths = CodexDataPaths.resolve(environment: ["CODEX_HOME": " /tmp/usagebar-codex "])

        #expect(paths.homeDirectory.path == "/tmp/usagebar-codex")
        #expect(paths.sessionDirectories.map(\.lastPathComponent) == ["sessions", "archived_sessions"])
        #expect(paths.priorityDatabaseURL.path == "/tmp/usagebar-codex/logs_2.sqlite")
    }

    @Test("Priority trace 跟随 CODEX_HOME")
    func readsPriorityTraceFromCodexHome() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let now = try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z"))
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessions = root.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)

        let taskStarted = #"{"timestamp":"2026-07-10T01:00:00.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"turn-home"}}"#
        try writeSession(
            to: sessions.appendingPathComponent("priority.jsonl"),
            line: taskStarted + "\n"
                + tokenRecordWithLast(
                    timestamp: "2026-07-10T01:01:00.000Z",
                    input: 100,
                    output: 10
                ),
            modifiedAt: now
        )

        var database: OpaquePointer?
        #expect(sqlite3_open(root.appendingPathComponent("logs_2.sqlite").path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        #expect(sqlite3_exec(database, "CREATE TABLE logs (ts INTEGER, feedback_log_body TEXT)", nil, nil, nil) == SQLITE_OK)
        try insertTrace(
            database: database,
            timestamp: Int64(now.timeIntervalSince1970) - 60,
            body: "turn.id=turn-home websocket request: {\"type\":\"response.create\",\"service_tier\":\"priority\",\"model\":\"gpt-5.6-sol\"}"
        )
        try insertTrace(
            database: database,
            timestamp: Int64(now.timeIntervalSince1970) - 59,
            body: "turn.id=turn-home websocket event: {\"type\":\"response.completed\",\"response\":{\"model\":\"gpt-5.6-terra\"}}"
        )

        let report = DailyTokenUsageReader.readToday(
            now: now,
            calendar: calendar,
            includePricingMetadata: true,
            environment: ["CODEX_HOME": root.path]
        )

        #expect(report?.events.first?.serviceTier == .priority)
        #expect(report?.events.first?.model == "gpt-5.6-terra")
    }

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

    @Test("使用单次增量抑制累计计数交错和重复快照")
    func containsInterleavedAndDuplicateCumulativeCounters() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                turnContextRecord(timestamp: "2026-07-10T01:00:00.000Z", model: "gpt-5.6-sol"),
                tokenRecordWithLast(timestamp: "2026-07-10T01:01:00.000Z", input: 100, output: 10),
                tokenRecordWithLast(timestamp: "2026-07-10T01:02:00.000Z", input: 20, output: 2),
                tokenRecordWithLast(timestamp: "2026-07-10T01:03:00.000Z", input: 120, output: 12),
                tokenRecordWithLast(timestamp: "2026-07-10T01:04:00.000Z", input: 120, output: 12),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        #expect(result.report.usage.inputTokens == 120)
        #expect(result.report.usage.outputTokens == 12)
        #expect(result.report.usage.totalTokens == 132)
        #expect(result.report.events.count == 2)
    }

    @Test("Priority turn 使用 trace 中的实际模型")
    func attributesPriorityTierAndResolvedModel() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                #"{"timestamp":"2026-07-10T01:00:00.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"turn-1"}}"#,
                tokenRecordWithLast(timestamp: "2026-07-10T01:01:00.000Z", input: 100, output: 10),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar,
            priorityTurns: ["turn-1": CodexPriorityTurn(model: "gpt-5.6-terra")]
        )

        let event = try #require(result.report.events.first)
        #expect(event.serviceTier == .priority)
        #expect(event.model == "gpt-5.6-terra")
    }

    @Test("分叉会话把首条继承累计值作为基线")
    func skipsInheritedForkBaseline() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))

        let result = DailyTokenUsageReader.summarize(
            lines: [
                #"{"timestamp":"2026-07-10T01:00:00.000Z","type":"session_meta","payload":{"forked_from_id":"parent-1"}}"#,
                tokenRecord(timestamp: "2026-07-10T01:01:00.000Z", input: 100, cachedInput: 20, output: 10, reasoningOutput: 4, total: 110),
                tokenRecord(timestamp: "2026-07-10T01:02:00.000Z", input: 130, cachedInput: 25, output: 15, reasoningOutput: 6, total: 145),
            ],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        #expect(result.report.usage.inputTokens == 30)
        #expect(result.report.usage.outputTokens == 5)
        #expect(result.report.usage.totalTokens == 35)
    }

    @Test("缺少累计值时仍采用 last_token_usage")
    func usesLastUsageWithoutCumulativeSnapshot() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let line = #"{"timestamp":"2026-07-10T01:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":40,"output_tokens":5}}}}"#

        let result = DailyTokenUsageReader.summarize(
            lines: [line],
            on: try #require(ISO8601DateFormatter().date(from: "2026-07-10T04:00:00Z")),
            calendar: calendar
        )

        #expect(result.report.usage.inputTokens == 40)
        #expect(result.report.usage.outputTokens == 5)
        #expect(result.report.usage.totalTokens == 45)
    }

    @Test("完整 GPT-5.5 和 GPT-5.6 美元费率表")
    func mapsAllSupportedDollarRates() {
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6")?.standard == .init(input: 5, cachedInput: 0.5, cacheWriteInput: 6.25, output: 30))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-sol")?.longContextThreshold == 272_000)
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-terra")?.standard == .init(input: 2.5, cachedInput: 0.25, cacheWriteInput: 3.125, output: 15))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.6-luna")?.priority == .init(input: 2, cachedInput: 0.2, cacheWriteInput: 2.5, output: 12))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.5")?.longContext == .init(input: 10, cachedInput: 1, output: 45))
        #expect(TokenDollarRateCard.rate(for: "gpt-5.5-cyber")?.standard == .init(input: 20, cachedInput: 2, output: 120))
        #expect(TokenDollarRateCard.rate(for: "codex-auto-review")?.standard == .init(input: 1.75, cachedInput: 0.175, output: 14))
    }

    @Test("逐事件应用长上下文、缓存写入和 Priority 价格")
    func pricesRequestLevelRules() {
        let report = DailyTokenUsageReport(
            usage: DailyTokenUsage(totalTokens: 420_000),
            modelUsages: [],
            events: [
                TokenUsageEvent(
                    model: "gpt-5.6-sol",
                    usage: DailyTokenUsage(
                        inputTokens: 300_000,
                        cachedInputTokens: 100_000,
                        outputTokens: 10_000,
                        totalTokens: 310_000
                    )
                ),
                TokenUsageEvent(
                    model: "gpt-5.6-sol",
                    usage: DailyTokenUsage(
                        inputTokens: 100_000,
                        cacheWriteInputTokens: 100_000,
                        totalTokens: 100_000
                    )
                ),
                TokenUsageEvent(
                    model: "gpt-5.6-sol",
                    usage: DailyTokenUsage(
                        inputTokens: 10_000,
                        outputTokens: 1_000,
                        totalTokens: 11_000
                    ),
                    serviceTier: .priority
                ),
            ]
        )

        let estimate = TokenDollarRateCard.estimate(for: report)

        // 长上下文 2.55 + 缓存写入 0.625 + Priority 0.16。
        #expect(abs(estimate.dollars - 3.335) < 0.000_001)
    }

    @Test("从只读 trace 数据库识别 Priority turn")
    func readsPriorityTurnsFromTraceDatabase() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let databaseURL = directory.appendingPathComponent("logs_2.sqlite")
        var database: OpaquePointer?
        #expect(sqlite3_open(databaseURL.path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        #expect(sqlite3_exec(database, "CREATE TABLE logs (ts INTEGER, feedback_log_body TEXT)", nil, nil, nil) == SQLITE_OK)
        let request = "turn.id=turn-9 websocket request: {\"type\":\"response.create\",\"service_tier\":\"priority\",\"model\":\"gpt-5.6-sol\"}"
        let response = "turn.id=turn-9 websocket event: {\"type\":\"response.completed\",\"response\":{\"model\":\"gpt-5.6-terra\"}}"
        try insertTrace(database: database, timestamp: 1_784_000_000, body: request)
        try insertTrace(database: database, timestamp: 1_784_000_001, body: response)
        sqlite3_close(database)
        database = nil

        let turns = CodexPriorityUsageReader.readTurns(
            from: Date(timeIntervalSince1970: 1_783_999_999),
            to: Date(timeIntervalSince1970: 1_784_000_002),
            databaseURL: databaseURL
        )

        #expect(turns["turn-9"]?.model == "gpt-5.6-terra")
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

    private func tokenRecordWithLast(
        timestamp: String,
        input: Int,
        output: Int
    ) -> String {
        """
        {"timestamp":"\(timestamp)","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":\(min(input, 100)),"output_tokens":\(min(output, 10)),"total_tokens":\(min(input, 100) + min(output, 10))},"total_token_usage":{"input_tokens":\(input),"output_tokens":\(output),"total_tokens":\(input + output)}}}}
        """
    }

    private func insertTrace(database: OpaquePointer?, timestamp: Int64, body: String) throws {
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(database, "INSERT INTO logs VALUES (?, ?)", -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, timestamp)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 2, body, -1, transient)
        try #require(sqlite3_step(statement) == SQLITE_DONE)
    }

    private func writeSession(to url: URL, line: String, modifiedAt: Date) throws {
        try Data("\(line)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
    }
}
