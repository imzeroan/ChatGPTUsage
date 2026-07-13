import Foundation

/// Codex 本机数据目录。
///
/// `CODEX_HOME` 表示 Codex 数据根目录；未设置或只包含空白时回退到 `~/.codex`。
struct CodexDataPaths: Sendable, Equatable {
    let homeDirectory: URL

    var sessionDirectories: [URL] {
        [
            homeDirectory.appendingPathComponent("sessions", isDirectory: true),
            homeDirectory.appendingPathComponent("archived_sessions", isDirectory: true),
        ]
    }

    var priorityDatabaseURL: URL {
        homeDirectory.appendingPathComponent("logs_2.sqlite", isDirectory: false)
    }

    static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> Self {
        let configuredHome = environment["CODEX_HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let homeDirectory: URL
        if let configuredHome, !configuredHome.isEmpty {
            // CODEX_HOME 通常为绝对路径，同时兼容用户手工配置的 `~`。
            let expandedPath = (configuredHome as NSString).expandingTildeInPath
            homeDirectory = URL(fileURLWithPath: expandedPath, isDirectory: true)
                .standardizedFileURL
        } else {
            homeDirectory = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent(".codex", isDirectory: true)
        }
        return Self(homeDirectory: homeDirectory)
    }

    static func sessionDirectories(for override: URL) -> [URL] {
        let sessions = override.standardizedFileURL
        guard sessions.lastPathComponent == "sessions" else {
            return [sessions]
        }
        return [
            sessions,
            sessions.deletingLastPathComponent()
                .appendingPathComponent("archived_sessions", isDirectory: true),
        ]
    }
}
