import Foundation

/// 当前自然日内，本机 Codex 会话记录所包含的 Token 用量汇总。
///
/// `inputTokens` 已包含命中缓存的输入 Token；`cachedInputTokens` 仅用于展示缓存命中规模，
/// 不应再与输入 Token 相加。
public struct DailyTokenUsage: Sendable, Equatable {
    public let inputTokens: Int64
    public let cachedInputTokens: Int64
    public let outputTokens: Int64
    public let reasoningOutputTokens: Int64
    public let totalTokens: Int64

    public init(
        inputTokens: Int64 = 0,
        cachedInputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        reasoningOutputTokens: Int64 = 0,
        totalTokens: Int64 = 0
    ) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
        self.totalTokens = totalTokens
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(
            inputTokens: lhs.inputTokens + rhs.inputTokens,
            cachedInputTokens: lhs.cachedInputTokens + rhs.cachedInputTokens,
            outputTokens: lhs.outputTokens + rhs.outputTokens,
            reasoningOutputTokens: lhs.reasoningOutputTokens + rhs.reasoningOutputTokens,
            totalTokens: lhs.totalTokens + rhs.totalTokens
        )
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

    public init(usage: DailyTokenUsage, modelUsages: [ModelTokenUsage]) {
        self.usage = usage
        self.modelUsages = modelUsages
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

        for modelUsage in report.modelUsages {
            guard let model = modelUsage.model,
                  let rate = rate(for: model)
            else {
                unknownModels.append(modelUsage.model ?? "未记录模型")
                unknownTokenCount += modelUsage.usage.totalTokens
                continue
            }
            dollars += rate.dollars(for: modelUsage.usage)
        }

        return DailyTokenDollarEstimate(
            dollars: dollars,
            unknownModels: Array(Set(unknownModels)).sorted(),
            unknownTokenCount: unknownTokenCount
        )
    }

    static func rate(for model: String) -> TokenDollarRate? {
        switch model.lowercased() {
        case "gpt-5.6", "gpt-5.6-sol":
            TokenDollarRate(input: 5, cachedInput: 0.5, output: 30)
        case "gpt-5.6-terra":
            TokenDollarRate(input: 2.5, cachedInput: 0.25, output: 15)
        case "gpt-5.6-luna":
            TokenDollarRate(input: 1, cachedInput: 0.1, output: 6)
        case "gpt-5.5", "gpt-5.5-2026-04-23":
            TokenDollarRate(input: 5, cachedInput: 0.5, output: 30)
        case "gpt-5.5-cyber", "gpt-5.5-cyber-preview":
            TokenDollarRate(input: 20, cachedInput: 2, output: 120)
        case "codex-auto-review", "gpt-5.3-codex":
            TokenDollarRate(input: 1.75, cachedInput: 0.175, output: 14)
        default:
            nil
        }
    }
}

struct TokenDollarRate: Equatable {
    let input: Double
    let cachedInput: Double
    let output: Double

    /// 根据 API 兼容的 Token 拆分计算美元费用。
    ///
    /// `cachedInputTokens` 是 `inputTokens` 的子集；推理输出已包含在 `outputTokens` 中。
    func dollars(for usage: DailyTokenUsage) -> Double {
        let uncachedInput = max(0, usage.inputTokens - usage.cachedInputTokens)
        return (
            Double(uncachedInput) * input
                + Double(usage.cachedInputTokens) * cachedInput
                + Double(usage.outputTokens) * output
        ) / 1_000_000
    }
}

/// 从本机 Codex 会话日志中提取 Token 计数。
///
/// 会话日志中的 `total_token_usage` 是单个会话内的累计值，因此按相邻计数的增量汇总，
/// 避免把同一个会话的累计值重复计入当天总数。
public enum DailyTokenUsageReader {
    /// 读取本机时区当前自然日的 Token 用量。
    ///
    /// 仅检查今天有写入的会话文件；即使会话从前一天开始，只要今天继续写入，也会被纳入。
    public static func readToday(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        sessionsDirectory: URL? = nil
    ) -> DailyTokenUsageReport? {
        let startOfDay = calendar.startOfDay(for: now)
        let fileManager = FileManager.default
        let sessionsDirectory = sessionsDirectory ?? defaultSessionsDirectory
        guard let enumerator = fileManager.enumerator(
            at: sessionsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return nil
        }

        var usage = DailyTokenUsage()
        var modelUsages = [String: DailyTokenUsage]()
        var foundTodayRecord = false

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
                calendar: calendar
            )
            usage = usage + result.report.usage
            merge(result.report.modelUsages, into: &modelUsages)
            foundTodayRecord = foundTodayRecord || result.foundTodayRecord
        }

        guard foundTodayRecord else {
            return nil
        }
        return makeReport(usage: usage, modelUsages: modelUsages)
    }

    static func summarize(
        lines: [String],
        on date: Date,
        calendar: Calendar
    ) -> (report: DailyTokenUsageReport, foundTodayRecord: Bool) {
        let startOfDay = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? .distantFuture
        let decoder = JSONDecoder()
        let iso8601Decoder = ISO8601DateFormatter()
        iso8601Decoder.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var previous: TokenCounts?
        var currentModel: String?
        var usage = DailyTokenUsage()
        var modelUsages = [String: DailyTokenUsage]()
        var foundTodayRecord = false

        for line in lines {
            guard let record = try? decoder.decode(SessionLogRecord.self, from: Data(line.utf8)) else {
                continue
            }

            if record.type == "turn_context", let model = record.payload.model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
                currentModel = model.lowercased()
                continue
            }

            guard record.payload.type == "token_count",
                  let current = record.payload.info?.totalTokenUsage,
                  let timestamp = iso8601Decoder.date(from: record.timestamp)
            else {
                continue
            }

            let delta = current.subtracting(previous)
            if timestamp >= startOfDay, timestamp < nextDay {
                usage = usage + delta
                let key = currentModel ?? unrecordedModelKey
                modelUsages[key] = (modelUsages[key] ?? .init()) + delta
                foundTodayRecord = true
            }
            previous = current
        }

        return (makeReport(usage: usage, modelUsages: modelUsages), foundTodayRecord)
    }

    private static let defaultSessionsDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/sessions", isDirectory: true)
    private static let unrecordedModelKey = "__usagebar_unrecorded_model__"

    private static func merge(_ source: [ModelTokenUsage], into target: inout [String: DailyTokenUsage]) {
        for modelUsage in source {
            let key = modelUsage.model ?? unrecordedModelKey
            target[key] = (target[key] ?? .init()) + modelUsage.usage
        }
    }

    private static func makeReport(
        usage: DailyTokenUsage,
        modelUsages: [String: DailyTokenUsage]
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
        return DailyTokenUsageReport(usage: usage, modelUsages: breakdown)
    }
}

private struct SessionLogRecord: Decodable {
    let timestamp: String
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String?
        let model: String?
        let info: Info?
    }

    struct Info: Decodable {
        let totalTokenUsage: TokenCounts?

        private enum CodingKeys: String, CodingKey {
            case totalTokenUsage = "total_token_usage"
        }
    }
}

private struct TokenCounts: Decodable {
    let inputTokens: Int64
    let cachedInputTokens: Int64
    let outputTokens: Int64
    let reasoningOutputTokens: Int64
    let totalTokens: Int64

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case outputTokens = "output_tokens"
        case reasoningOutputTokens = "reasoning_output_tokens"
        case totalTokens = "total_tokens"
    }

    func subtracting(_ previous: Self?) -> DailyTokenUsage {
        DailyTokenUsage(
            inputTokens: positiveDifference(inputTokens, previous?.inputTokens),
            cachedInputTokens: positiveDifference(cachedInputTokens, previous?.cachedInputTokens),
            outputTokens: positiveDifference(outputTokens, previous?.outputTokens),
            reasoningOutputTokens: positiveDifference(reasoningOutputTokens, previous?.reasoningOutputTokens),
            totalTokens: positiveDifference(totalTokens, previous?.totalTokens)
        )
    }

    private func positiveDifference(_ value: Int64, _ previousValue: Int64?) -> Int64 {
        max(0, value - (previousValue ?? 0))
    }
}
