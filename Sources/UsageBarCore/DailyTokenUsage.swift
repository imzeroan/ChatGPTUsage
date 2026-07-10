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
    ) -> DailyTokenUsage? {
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
            usage = usage + result.usage
            foundTodayRecord = foundTodayRecord || result.foundTodayRecord
        }

        return foundTodayRecord ? usage : nil
    }

    static func summarize(
        lines: [String],
        on date: Date,
        calendar: Calendar
    ) -> (usage: DailyTokenUsage, foundTodayRecord: Bool) {
        let startOfDay = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? .distantFuture
        let decoder = JSONDecoder()
        let iso8601Decoder = ISO8601DateFormatter()
        iso8601Decoder.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var previous: TokenCounts?
        var usage = DailyTokenUsage()
        var foundTodayRecord = false

        for line in lines {
            guard let record = try? decoder.decode(TokenCountLogRecord.self, from: Data(line.utf8)),
                  record.payload.type == "token_count",
                  let current = record.payload.info?.totalTokenUsage,
                  let timestamp = iso8601Decoder.date(from: record.timestamp)
            else {
                continue
            }

            let delta = current.subtracting(previous)
            if timestamp >= startOfDay, timestamp < nextDay {
                usage = usage + delta
                foundTodayRecord = true
            }
            previous = current
        }

        return (usage, foundTodayRecord)
    }

    private static let defaultSessionsDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/sessions", isDirectory: true)
}

private struct TokenCountLogRecord: Decodable {
    let timestamp: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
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
