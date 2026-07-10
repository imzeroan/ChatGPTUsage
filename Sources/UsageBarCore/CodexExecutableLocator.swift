import Foundation

/// 在不使用 Shell 的前提下定位本机 Codex 可执行文件。
public enum CodexExecutableLocator {
    public static func locate(
        customPath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> URL {
        if let customPath, !customPath.isEmpty {
            let url = URL(fileURLWithPath: customPath)
            guard fileManager.isExecutableFile(atPath: url.path) else {
                throw UsageProviderError.codexNotFound
            }
            return url
        }

        let applicationCandidates = [
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/usr/local/bin/codex",
            "/opt/homebrew/bin/codex",
        ]

        for path in applicationCandidates where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        if let pathValue = environment["PATH"] {
            for component in pathValue.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(component)).appendingPathComponent("codex")
                if fileManager.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }

        throw UsageProviderError.codexNotFound
    }
}
