import Foundation
import SQLite3

/// Codex trace 数据库中可与会话 `turn_id` 关联的 Priority 请求。
struct CodexPriorityTurn: Sendable, Equatable {
    let model: String?
}

/// 只读解析 Codex trace 数据库中的 Priority 元数据。
///
/// 数据库正文只在内存中用于识别 `turn_id`、`service_tier` 和实际模型，不会输出或持久化。
enum CodexPriorityUsageReader {
    static func readTurns(
        from start: Date,
        to end: Date,
        databaseURL: URL? = nil
    ) -> [String: CodexPriorityTurn] {
        let databaseURL = databaseURL ?? CodexDataPaths.resolve().priorityDatabaseURL
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            return [:]
        }

        var database: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return [:]
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 250)

        let query = """
        SELECT ts, feedback_log_body
        FROM logs
        WHERE ts >= ? AND ts < ?
          AND (
            feedback_log_body LIKE '%websocket request:%'
            OR feedback_log_body LIKE '%response.completed%'
          )
        ORDER BY rowid
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
            return [:]
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(start.timeIntervalSince1970))
        sqlite3_bind_int64(statement, 2, Int64(end.timeIntervalSince1970))

        var priorityTurns: [String: CodexPriorityTurn] = [:]
        var completedModels: [String: String] = [:]

        while sqlite3_step(statement) == SQLITE_ROW {
            guard let body = text(from: statement, column: 1) else {
                continue
            }

            if let completed = parseCompletedResponse(body) {
                completedModels[completed.turnID] = completed.model
                if priorityTurns[completed.turnID] != nil {
                    priorityTurns[completed.turnID] = CodexPriorityTurn(model: completed.model)
                }
                continue
            }

            guard let request = parsePriorityRequest(body) else {
                continue
            }
            priorityTurns[request.turnID] = CodexPriorityTurn(
                model: completedModels[request.turnID] ?? request.model
            )
        }
        return priorityTurns
    }

    private static let requestMarker = "websocket request:"
    private static let responseMarker = "websocket event:"

    private static func parsePriorityRequest(_ body: String) -> (turnID: String, model: String?)? {
        guard let marker = body.range(of: requestMarker) else {
            return nil
        }
        let prefix = String(body[..<marker.lowerBound])
        let json = body[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = json.data(using: .utf8),
              let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              request["type"] as? String == "response.create",
              request["service_tier"] as? String == "priority",
              let turnID = value(named: "turn.id", in: prefix)
                ?? value(named: "turn_id", in: prefix)
                ?? request["turn_id"] as? String,
              !turnID.isEmpty
        else {
            return nil
        }
        return (turnID, request["model"] as? String)
    }

    private static func parseCompletedResponse(_ body: String) -> (turnID: String, model: String)? {
        guard let marker = body.range(of: responseMarker) else {
            return nil
        }
        let prefix = String(body[..<marker.lowerBound])
        let json = body[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = json.data(using: .utf8),
              let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              event["type"] as? String == "response.completed",
              let response = event["response"] as? [String: Any],
              let model = response["model"] as? String,
              let turnID = value(named: "turn.id", in: prefix)
                ?? value(named: "turn_id", in: prefix),
              !turnID.isEmpty,
              !model.isEmpty
        else {
            return nil
        }
        return (turnID, model)
    }

    private static func value(named name: String, in text: String) -> String? {
        guard let range = text.range(of: "\(name)=") else {
            return nil
        }
        let value = text[range.upperBound...].prefix {
            !$0.isWhitespace && $0 != "," && $0 != "]" && $0 != ")"
        }
        return value.isEmpty ? nil : String(value)
    }

    private static func text(from statement: OpaquePointer?, column: Int32) -> String? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL,
              let value = sqlite3_column_text(statement, column)
        else {
            return nil
        }
        return String(cString: value)
    }
}
