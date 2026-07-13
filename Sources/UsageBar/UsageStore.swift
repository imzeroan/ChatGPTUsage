import AppKit
import Combine
import Foundation
import UsageBarCore

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var dailyTokenUsage: DailyTokenUsage?
    @Published private(set) var dailyTokenDollarEstimate: DailyTokenDollarEstimate?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: UsageProviderError?
    @Published private(set) var now = Date()

    private let settings: AppSettings
    private let cache = UsageCache()
    private let provider: CodexUsageProvider
    private var refreshTask: Task<Void, Never>?
    private var dailyTokenRefreshTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var systemObservers: [NSObjectProtocol] = []
    private var hasStarted = false
    private var consecutiveFailures = 0

    init(settings: AppSettings) {
        self.settings = settings
        let provider = CodexUsageProvider(customPath: { [weak settings] in
            settings?.customCodexPath
        })
        self.provider = provider
        provider.onUsageChanged = { [weak self] in
            self?.refreshSoon()
        }
    }

    func start() {
        guard !hasStarted else {
            return
        }
        hasStarted = true

        if let cached = cache.load() {
            snapshot = cached
        }

        observeSystemSignals()
        startRefreshLoop()
        startDailyTokenRefreshLoop()
        startClockLoop()
    }

    func refresh() async {
        guard !isRefreshing else {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let freshSnapshot = try await provider.fetchUsage()
            snapshot = freshSnapshot
            cache.save(freshSnapshot)
            lastError = nil
            consecutiveFailures = 0
        } catch let error as UsageProviderError {
            lastError = error
            consecutiveFailures += 1
        } catch {
            lastError = .unavailable("暂时无法读取 Usage，请检查网络后重试。")
            consecutiveFailures += 1
        }
    }

    func refreshIfNeeded() {
        guard snapshot == nil || isSnapshotStale else {
            return
        }
        refreshSoon()
    }

    func refreshSoon() {
        guard !isRefreshing else {
            return
        }
        Task { @MainActor [weak self] in
            await self?.refresh()
        }
    }

    func restartDailyTokenRefreshLoop() {
        guard hasStarted else {
            return
        }
        startDailyTokenRefreshLoop()
    }

    func refreshDailyTokenUsageSoon() {
        Task { @MainActor [weak self] in
            await self?.refreshDailyTokenUsage()
        }
    }

    func restartRefreshLoop() {
        guard hasStarted else {
            return
        }
        startRefreshLoop()
        refreshSoon()
    }

    func resetProvider() {
        provider.stop()
        lastError = nil
        refreshSoon()
    }

    var isSnapshotStale: Bool {
        guard let snapshot else {
            return false
        }
        return now.timeIntervalSince(snapshot.fetchedAt) > 5 * 60
    }

    private func startRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }

                await self.refresh()
                let seconds = self.nextRefreshDelay
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    private func startClockLoop() {
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }

                self.now = Date()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func startDailyTokenRefreshLoop() {
        dailyTokenRefreshTask?.cancel()

        guard settings.showDailyTokenUsage else {
            dailyTokenUsage = nil
            return
        }

        dailyTokenRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }

                await self.refreshDailyTokenUsage()
                let seconds = Double(self.settings.dailyTokenRefreshInterval.rawValue)
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    private var nextRefreshDelay: Double {
        guard consecutiveFailures > 0 else {
            return Double(settings.refreshInterval.rawValue)
        }

        let retryDelays: [Double] = [60, 120, 300, 900]
        return retryDelays[min(consecutiveFailures - 1, retryDelays.count - 1)]
    }

    private func refreshDailyTokenUsage() async {
        guard settings.showDailyTokenUsage else {
            dailyTokenUsage = nil
            dailyTokenDollarEstimate = nil
            return
        }

        let includePricingMetadata = settings.showTokenDollarEstimate
        let report = await Task.detached(priority: .utility) {
            DailyTokenUsageReader.readToday(includePricingMetadata: includePricingMetadata)
        }.value
        dailyTokenUsage = report?.usage
        if settings.showTokenDollarEstimate, let report {
            dailyTokenDollarEstimate = TokenDollarRateCard.estimate(for: report)
        } else {
            dailyTokenDollarEstimate = nil
        }
    }

    private func observeSystemSignals() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        systemObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshSoon()
                }
            }
        )

        systemObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshIfNeeded()
                }
            }
        )
    }
}
