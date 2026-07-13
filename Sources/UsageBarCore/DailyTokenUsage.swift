import Foundation

/// 当前自然日内，本机 Codex 会话记录所包含的 Token 用量汇总。
///
/// `inputTokens` 已包含命中缓存的输入 Token；`cachedInputTokens` 仅用于展示缓存命中规模，
/// 不应再与输入 Token 相加。
public struct DailyTokenUsage: Sendable, Equatable {
    public let inputTokens: Int64
    public let cachedInputTokens: Int64
    /// 写入显式 Prompt Cache 的输入 Token；它是 `inputTokens` 的子集。
    public let cacheWriteInputTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64

    public init(
        inputTokens: Int64 = 0,
        cachedInputTokens: Int64 = 0,
        cacheWriteInputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        reasoningOutputTokens: Int64 = 0,
        totalTokens: Int64 = 0
    ) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteInputTokens = cacheWriteInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
        self.totalTokens = totalTokens
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(
            inputTokens: lhs.inputTokens + rhs.inputTokens,
            cachedInputTokens: lhs.cachedInputTokens + rhs.cachedInputTokens,
            cacheWriteInputTokens: lhs.cacheWriteInputTokens + rhs.cacheWriteInputTokens,
            outputTokens: lhs.outputTokens + rhs.outputTokens,
            reasoningOutputTokens: lhs.reasoningOutputTokens + rhs.reasoningOutputTokens,
            totalTokens: lhs.totalTokens + rhs.totalTokens
        )
    }

    var isZero: Bool {
        inputTokens == 0
            && cachedInputTokens == 0
            && cacheWriteInputTokens == 0
            && outputTokens == 0
            && reasoningOutputTokens == 0
            && totalTokens == 0
    }
}

/// 单次 Token 增量所使用的 API 服务层级。
public enum TokenServiceTier: String, Sendable, Equatable {
    case standard
    case priority
}

/// 一次可独立计价的 Token 增量。
///
/// 长上下文和 Priority 都按单次请求计价，因此不能只保留“自然日 + 模型”的聚合结果。
public struct TokenUsageEvent: Sendable, Equatable {
    public let model: String?
    public let usage: DailyTokenUsage
    public let serviceTier: TokenServiceTier

    public init(
        model: String?,
        usage: DailyTokenUsage,
        serviceTier: TokenServiceTier = .standard
    ) {
        self.model = model
        self.usage = usage
        self.serviceTier = serviceTier
    }
}

/// 单个模型在当前自然日内的本机会话 Token 用量。
public struct ModelTokenUsage: Sendable, Equatable, Identifiable {
    /// `nil` 表示会话日志中没有可关联的模型记录。
    public let model: String?
    public let usage: DailyTokenUsage

    public init(model: String?, usage: DailyTokenUsage) {
        self.model = model
        self.usage = usage
    }

    public var id: String {
        model ?? "unrecorded-model"
    }
}

/// 本机自然日的 Token 汇总，以及可用于美元费用估算的模型维度拆分。
public struct DailyTokenUsageReport: Sendable, Equatable {
    public let usage: DailyTokenUsage
    public let modelUsages: [ModelTokenUsage]
    public let events: [TokenUsageEvent]

    public init(
        usage: DailyTokenUsage,
        modelUsages: [ModelTokenUsage],
        events: [TokenUsageEvent] = []
    ) {
        self.usage = usage
        self.modelUsages = modelUsages
        self.events = events
    }
}

/// 基于公开 API 标价推导的美元费用估算。
///
/// 它只表示本机可见会话中、模型费率已知的部分，不是 ChatGPT 账户账单或实际扣费记录。
public struct DailyTokenDollarEstimate: Sendable, Equatable {
    public let dollars: Double
    public let unknownModels: [String]
    public let unknownTokenCount: Int64

    public init(dollars: Double, unknownModels: [String], unknownTokenCount: Int64) {
        self.dollars = dollars
        self.unknownModels = unknownModels
        self.unknownTokenCount = unknownTokenCount
    }

    public var hasUnknownPricing: Bool {
        !unknownModels.isEmpty
    }
}

/// 当前内置的美元费用估算费率表。
///
/// 费率来源：2026-07 的 OpenAI API 公布价；单位为每百万 Token 的美元。
/// `codex-auto-review` 是 Codex 代码审查的日志模型名，映射至 GPT-5.3-Codex 费率。
public enum TokenDollarRateCard {
    public static let version = "2026-07"

    public static func estimate(for report: DailyTokenUsageReport) -> DailyTokenDollarEstimate {
        var dollars = 0.0
        var unknownModels: [String] = []
        var unknownTokenCount: Int64 = 0

        if report.events.isEmpty {
            // 聚合数据无法判断单次请求是否越过长上下文阈值，只能按标准价保守降级。
            for modelUsage in report.modelUsages {
                guard let model = modelUsage.model,
                      let rate = rate(for: model)
                else {
                    unknownModels.append(modelUsage.model ?? "未记录模型")
                    unknownTokenCount += modelUsage.usage.totalTokens
                    continue
                }
                dollars += rate.standard.dollars(for: modelUsage.usage)
            }
        } else {
            for event in report.events {
                guard let model = event.model,
                  let rate = rate(for: model)
                else {
                    unknownModels.append(event.model ?? "未记录模型")
                    unknownTokenCount += event.usage.totalTokens
                    continue
                }
                dollars += rate.dollars(for: event.usage, serviceTier: event.serviceTier)
            }
        }

        return DailyTokenDollarEstimate(
            dollars: dollars,
            unknownModels: Array(Set(unknownModels)).sorted(),
            unknownTokenCount: unknownTokenCount
        )
    }

    static func rate(for model: String) -> TokenDollarRate? {
        switch normalizedModel(model) {
        case "gpt-5.6", "gpt-5.6-sol":
            TokenDollarRate(
                input: 5,
                cachedInput: 0.5,
                output: 30,
                cacheWriteInput: 6.25,
                longContextThreshold: 272_000,
                longContext: .init(input: 10, cachedInput: 1, cacheWriteInput: 12.5, output: 45),
                priority: .init(input: 10, cachedInput: 1, cacheWriteInput: 12.5, output: 60)
            )
        case "gpt-5.6-terra":
            TokenDollarRate(
                input: 2.5,
                cachedInput: 0.25,
                output: 15,
                cacheWriteInput: 3.125,
                longContextThreshold: 272_000,
                longContext: .init(input: 5, cachedInput: 0.5, cacheWriteInput: 6.25, output: 22.5),
                priority: .init(input: 5, cachedInput: 0.5, cacheWriteInput: 6.25, output: 30)
            )
        case "gpt-5.6-luna":
            TokenDollarRate(
                input: 1,
                cachedInput: 0.1,
                output: 6,
                cacheWriteInput: 1.25,
                longContextThreshold: 272_000,
                longContext: .init(input: 2, cachedInput: 0.2, cacheWriteInput: 2.5, output: 9),
                priority: .init(input: 2, cachedInput: 0.2, cacheWriteInput: 2.5, output: 12)
            )
        case "gpt-5.5", "gpt-5.5-2026-04-23":
            TokenDollarRate(
                input: 5,
                cachedInput: 0.5,
                output: 30,
                longContextThreshold: 272_000,
                longContext: .init(input: 10, cachedInput: 1, output: 45),
                priority: .init(input: 12.5, cachedInput: 1.25, output: 75)
            )
        case "gpt-5.5-cyber", "gpt-5.5-cyber-preview":
            TokenDollarRate(input: 20, cachedInput: 2, output: 120)
        case "codex-auto-review", "gpt-5.3-codex":
            TokenDollarRate(input: 1.75, cachedInput: 0.175, output: 14)
        default:
            nil
        }
    }

    private static func normalizedModel(_ model: String) -> String {
        var value = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("openai/") {
            value.removeFirst("openai/".count)
        }
        if value == "gpt-5.6" {
            return "gpt-5.6-sol"
        }
        return value
    }
}

struct TokenDollarRate: Equatable {
    let standard: TokenDollarRateTier
    let longContextThreshold: Int64?
    let longContext: TokenDollarRateTier?
    let priority: TokenDollarRateTier?

    var input: Double { standard.input }
    var cachedInput: Double { standard.cachedInput }
    var output: Double { standard.output }

    init(
        input: Double,
        cachedInput: Double,
        output: Double,
        cacheWriteInput: Double? = nil,
        longContextThreshold: Int64? = nil,
        longContext: TokenDollarRateTier? = nil,
        priority: TokenDollarRateTier? = nil
    ) {
        standard = TokenDollarRateTier(
            input: input,
            cachedInput: cachedInput,
            cacheWriteInput: cacheWriteInput,
            output: output
        )
        self.longContextThreshold = longContextThreshold
        self.longContext = longContext
        self.priority = priority
    }

    /// 根据 API 兼容的 Token 拆分计算美元费用。
    ///
    /// `cachedInputTokens` 是 `inputTokens` 的子集；推理输出已包含在 `outputTokens` 中。
    func dollars(
        for usage: DailyTokenUsage,
        serviceTier: TokenServiceTier = .standard
    ) -> Double {
        let exceedsLongContext = longContextThreshold.map { usage.inputTokens > $0 } ?? false
        let tier: TokenDollarRateTier
        if serviceTier == .priority,
           !exceedsLongContext,
           let priority {
            // OpenAI Priority 当前不支持超过 272K 输入的长上下文请求；这种情况回退长上下文标准价。
            tier = priority
        } else if exceedsLongContext, let longContext {
            tier = longContext
        } else {
            tier = standard
        }
        return tier.dollars(for: usage)
    }
}

struct TokenDollarRateTier: Equatable {
    let input: Double
    let cachedInput: Double
    let cacheWriteInput: Double?
    let output: Double

    init(
        input: Double,
        cachedInput: Double,
        cacheWriteInput: Double? = nil,
        output: Double
    ) {
        self.input = input
        self.cachedInput = cachedInput
        self.cacheWriteInput = cacheWriteInput
        self.output = output
    }

    func dollars(for usage: DailyTokenUsage) -> Double {
        let input = max(0, usage.inputTokens)
        let cached = min(max(0, usage.cachedInputTokens), input)
        let remainingAfterCache = input - cached
        let cacheWrite = min(max(0, usage.cacheWriteInputTokens), remainingAfterCache)
        let uncachedInput = remainingAfterCache - cacheWrite
        return (
            Double(uncachedInput) * self.input
                + Double(cached) * cachedInput
                + Double(cacheWrite) * (cacheWriteInput ?? self.input)
                + Double(max(0, usage.outputTokens)) * output
        ) / 1_000_000
    }
}

/// 从本机 Codex 会话日志中提取 Token 计数。
///
/// 优先使用会话日志的 `last_token_usage` 表示单次增量，并用 `total_token_usage` 的历史
/// 高水位抑制重复快照、累计回退和交错 lineage；缺少单次增量时才使用累计增长。
public enum DailyTokenUsageReader {
    /// 读取本机时区当前自然日的 Token 用量。
    ///
    /// 检查活动和归档目录中今天有写入的会话文件；即使会话从前一天开始，只要今天继续写入，也会被纳入。
    public static func readToday(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        sessionsDirectory: URL? = nil,
        includePricingMetadata: Bool = false,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> DailyTokenUsageReport? {
        let startOfDay = calendar.startOfDay(for: now)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? .distantFuture
        let fileManager = FileManager.default
        let dataPaths = CodexDataPaths.resolve(environment: environment, fileManager: fileManager)
        let sessionDirectories = sessionsDirectory.map(CodexDataPaths.sessionDirectories(for:))
            ?? dataPaths.sessionDirectories
        let priorityTurns = includePricingMetadata
            ? CodexPriorityUsageReader.readTurns(
                from: startOfDay,
                to: nextDay,
                databaseURL: dataPaths.priorityDatabaseURL
            )
            : [:]

        var usage = DailyTokenUsage()
        var modelUsages = [String: DailyTokenUsage]()
        var events: [TokenUsageEvent] = []
        var foundTodayRecord = false

        for directory in sessionDirectories {
            guard let enumerator = fileManager.enumerator(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                continue
            }

            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension == "jsonl" else {
                    continue
                }

                let values = try? fileURL.resourceValues(forKeys: [
                    .contentModificationDateKey,
                    .isRegularFileKey,
                ])
                guard values?.isRegularFile == true,
                      let modifiedAt = values?.contentModificationDate,
                      modifiedAt >= startOfDay,
                      let source = try? String(contentsOf: fileURL, encoding: .utf8)
                else {
                    continue
                }

                let result = summarize(
                    lines: source.split(whereSeparator: \.isNewline).map(String.init),
                    on: now,
                    calendar: calendar,
                    priorityTurns: priorityTurns
                )
                usage = usage + result.report.usage
                merge(result.report.modelUsages, into: &modelUsages)
                events.append(contentsOf: result.report.events)
                foundTodayRecord = foundTodayRecord || result.foundTodayRecord
            }
        }

        guard foundTodayRecord else {
            return nil
        }
        return makeReport(usage: usage, modelUsages: modelUsages, events: events)
    }

    static func summarize(
        lines: [String],
        on date: Date,
        calendar: Calendar,
        priorityTurns: [String: CodexPriorityTurn] = [:]
    ) -> (report: DailyTokenUsageReport, foundTodayRecord: Bool) {
        let startOfDay = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? .distantFuture
        let decoder = JSONDecoder()
        let fractionalTimestamp = ISO8601DateFormatter()
        fractionalTimestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plainTimestamp = ISO8601DateFormatter()

        var counter = TokenCounterTracker()
        var currentModel: String?
        var currentTurnID: String?
        var usage = DailyTokenUsage()
        var modelUsages = [String: DailyTokenUsage]()
        var events: [TokenUsageEvent] = []
        var foundTodayRecord = false

        for line in lines {
            guard let record = try? decoder.decode(SessionLogRecord.self, from: Data(line.utf8)) else {
                continue
            }

            if record.type == "session_meta" {
                counter.isForked = record.payload.forkedFromID != nil
                continue
            }

            if record.type == "turn_context" {
                if let model = record.payload.modelEvidence {
                    currentModel = model
                }
                continue
            }

            if record.payload.type == "task_started" {
                currentTurnID = record.payload.turnID
                continue
            }

            guard record.payload.type == "token_count",
                  let timestamp = fractionalTimestamp.date(from: record.timestamp)
                    ?? plainTimestamp.date(from: record.timestamp)
            else {
                continue
            }

            let info = record.payload.info
            let delta = counter.delta(
                total: info?.totalTokenUsage,
                last: info?.lastTokenUsage
            )
            if timestamp >= startOfDay, timestamp < nextDay {
                foundTodayRecord = true
                guard !delta.isZero else {
                    continue
                }

                let turnID = record.payload.turnID ?? currentTurnID
                let priority = turnID.flatMap { priorityTurns[$0] }
                let model = priority?.model
                    ?? info?.modelEvidence
                    ?? record.payload.modelEvidence
                    ?? currentModel
                let serviceTier: TokenServiceTier = priority == nil ? .standard : .priority
                usage = usage + delta
                let key = model ?? unrecordedModelKey
                modelUsages[key] = (modelUsages[key] ?? .init()) + delta
                events.append(
                    TokenUsageEvent(
                        model: model,
                        usage: delta,
                        serviceTier: serviceTier
                    )
                )
            }
        }

        return (
            makeReport(usage: usage, modelUsages: modelUsages, events: events),
            foundTodayRecord
        )
    }

    private static let unrecordedModelKey = "__usagebar_unrecorded_model__"

    private static func merge(_ source: [ModelTokenUsage], into target: inout [String: DailyTokenUsage]) {
        for modelUsage in source {
            let key = modelUsage.model ?? unrecordedModelKey
            target[key] = (target[key] ?? .init()) + modelUsage.usage
        }
    }

    private static func makeReport(
        usage: DailyTokenUsage,
        modelUsages: [String: DailyTokenUsage],
        events: [TokenUsageEvent] = []
    ) -> DailyTokenUsageReport {
        let breakdown = modelUsages
            .map { key, modelUsage in
                ModelTokenUsage(
                    model: key == unrecordedModelKey ? nil : key,
                    usage: modelUsage
                )
            }
            .sorted { lhs, rhs in
                (lhs.model ?? "~") < (rhs.model ?? "~")
            }
        return DailyTokenUsageReport(usage: usage, modelUsages: breakdown, events: events)
    }

}

private struct SessionLogRecord: Decodable {
    let timestamp: String
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String?
        let model: String?
        let modelName: String?
        let turnIDValue: String?
        let turnIDCamelValue: String?
        let id: String?
        let forkedFromID: String?
        let info: Info?

        private enum CodingKeys: String, CodingKey {
            case type
            case model
            case modelName = "model_name"
            case turnIDValue = "turn_id"
            case turnIDCamelValue = "turnId"
            case id
            case forkedFromID = "forked_from_id"
            case info
        }

        var turnID: String? {
            turnIDValue ?? turnIDCamelValue ?? id ?? info?.turnID
        }

        var modelEvidence: String? {
            Self.normalizedModel(model ?? modelName)
                ?? info?.modelEvidence
        }

        private static func normalizedModel(_ model: String?) -> String? {
            guard let value = model?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty
            else {
                return nil
            }
            return value.lowercased()
        }
    }

    struct Info: Decodable {
        let totalTokenUsage: TokenCounts?
        let lastTokenUsage: TokenCounts?
        let model: String?
        let modelName: String?
        let turnIDValue: String?
        let turnIDCamelValue: String?

        private enum CodingKeys: String, CodingKey {
            case totalTokenUsage = "total_token_usage"
            case lastTokenUsage = "last_token_usage"
            case model
            case modelName = "model_name"
            case turnIDValue = "turn_id"
            case turnIDCamelValue = "turnId"
        }

        var turnID: String? {
            turnIDValue ?? turnIDCamelValue
        }

        var modelEvidence: String? {
            guard let value = (model ?? modelName)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty
            else {
                return nil
            }
            return value.lowercased()
        }
    }
}

private struct TokenCounterTracker {
    var isForked = false
    private var watermark: TokenCounts?
    private var seenTotals = Set<TokenCounts>()
    private var hasSeenTotal = false

    mutating func delta(total: TokenCounts?, last: TokenCounts?) -> DailyTokenUsage {
        guard let total else {
            return last?.usage ?? .init()
        }

        guard seenTotals.insert(total).inserted else {
            return .init()
        }

        let growth = total.subtracting(watermark)
        defer {
            watermark = total.componentwiseMaximum(with: watermark)
            hasSeenTotal = true
        }

        // Fork 日志的第一条累计值可能继承父会话；没有单次增量时只能把它作为基线。
        if isForked, !hasSeenTotal, last == nil {
            return .init()
        }

        guard let last else {
            return growth
        }
        // `last_token_usage` 给出单次增量，累计增长则负责抑制重复快照和交错 lineage。
        return last.componentwiseMinimum(with: growth).usage
    }
}

private struct TokenCounts: Decodable, Hashable {
    let inputTokens: Int64
    let cachedInputTokens: Int64
    let cacheWriteInputTokens: Int64
    let outputTokens: Int64
    let reasoningOutputTokens: Int64
    let totalTokens: Int64

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheWriteInputTokens = "cache_write_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
        case outputTokens = "output_tokens"
        case reasoningOutputTokens = "reasoning_output_tokens"
        case totalTokens = "total_tokens"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = max(0, try container.decodeIfPresent(Int64.self, forKey: .inputTokens) ?? 0)
        cachedInputTokens = max(
            0,
            try container.decodeIfPresent(Int64.self, forKey: .cachedInputTokens)
                ?? container.decodeIfPresent(Int64.self, forKey: .cacheReadInputTokens)
                ?? 0
        )
        cacheWriteInputTokens = max(
            0,
            try container.decodeIfPresent(Int64.self, forKey: .cacheWriteInputTokens)
                ?? container.decodeIfPresent(Int64.self, forKey: .cacheCreationInputTokens)
                ?? 0
        )
        outputTokens = max(0, try container.decodeIfPresent(Int64.self, forKey: .outputTokens) ?? 0)
        reasoningOutputTokens = max(
            0,
            try container.decodeIfPresent(Int64.self, forKey: .reasoningOutputTokens) ?? 0
        )
        totalTokens = max(
            0,
            try container.decodeIfPresent(Int64.self, forKey: .totalTokens)
                ?? inputTokens + outputTokens
        )
    }

    var usage: DailyTokenUsage {
        DailyTokenUsage(
            inputTokens: inputTokens,
            cachedInputTokens: cachedInputTokens,
            cacheWriteInputTokens: cacheWriteInputTokens,
            outputTokens: outputTokens,
            reasoningOutputTokens: reasoningOutputTokens,
            totalTokens: totalTokens
        )
    }

    func subtracting(_ previous: Self?) -> DailyTokenUsage {
        DailyTokenUsage(
            inputTokens: positiveDifference(inputTokens, previous?.inputTokens),
            cachedInputTokens: positiveDifference(cachedInputTokens, previous?.cachedInputTokens),
            cacheWriteInputTokens: positiveDifference(
                cacheWriteInputTokens,
                previous?.cacheWriteInputTokens
            ),
            outputTokens: positiveDifference(outputTokens, previous?.outputTokens),
            reasoningOutputTokens: positiveDifference(reasoningOutputTokens, previous?.reasoningOutputTokens),
            totalTokens: positiveDifference(totalTokens, previous?.totalTokens)
        )
    }

    func componentwiseMaximum(with other: Self?) -> Self {
        let other = other ?? Self.zero
        return Self(
            inputTokens: max(inputTokens, other.inputTokens),
            cachedInputTokens: max(cachedInputTokens, other.cachedInputTokens),
            cacheWriteInputTokens: max(cacheWriteInputTokens, other.cacheWriteInputTokens),
            outputTokens: max(outputTokens, other.outputTokens),
            reasoningOutputTokens: max(reasoningOutputTokens, other.reasoningOutputTokens),
            totalTokens: max(totalTokens, other.totalTokens)
        )
    }

    func componentwiseMinimum(with other: DailyTokenUsage) -> Self {
        Self(
            inputTokens: min(inputTokens, other.inputTokens),
            cachedInputTokens: min(cachedInputTokens, other.cachedInputTokens),
            cacheWriteInputTokens: min(cacheWriteInputTokens, other.cacheWriteInputTokens),
            outputTokens: min(outputTokens, other.outputTokens),
            reasoningOutputTokens: min(reasoningOutputTokens, other.reasoningOutputTokens),
            totalTokens: min(totalTokens, other.totalTokens)
        )
    }

    private init(
        inputTokens: Int64,
        cachedInputTokens: Int64,
        cacheWriteInputTokens: Int64,
        outputTokens: Int64,
        reasoningOutputTokens: Int64,
        totalTokens: Int64
    ) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.cacheWriteInputTokens = cacheWriteInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
        self.totalTokens = totalTokens
    }

    private static let zero = Self(
        inputTokens: 0,
        cachedInputTokens: 0,
        cacheWriteInputTokens: 0,
        outputTokens: 0,
        reasoningOutputTokens: 0,
        totalTokens: 0
    )

    private func positiveDifference(_ value: Int64, _ previousValue: Int64?) -> Int64 {
        max(0, value - (previousValue ?? 0))
    }
}
