import Foundation

/// 仅保存 UI 所需的脱敏 Usage 快照，用于离线和服务暂时不可用时的降级展示。
@MainActor
public final class UsageCache {
    private let fileManager: FileManager
    private let fileURL: URL

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        fileURL = appSupport
            .appendingPathComponent("UsageBar", isDirectory: true)
            .appendingPathComponent("usage-snapshot.json", isDirectory: false)
    }

    public func load() -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }

    public func save(_ snapshot: UsageSnapshot) {
        do {
            try fileManager.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 缓存失败不影响正常展示；也不记录可能包含上下文的底层错误。
        }
    }
}
