import Combine
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Hashable {
        case detailed
        case compact
        case segmented
        case indicators
        case iconOnly

        var id: String { rawValue }

        var title: String {
            switch self {
            case .detailed: "彩色标签"
            case .compact: "双色数字"
            case .segmented: "迷你刻度"
            case .indicators: "状态圆点"
            case .iconOnly: "双色图标"
            }
        }
    }

    enum RefreshInterval: Int, CaseIterable, Identifiable, Hashable {
        case oneMinute = 60
        case twoMinutes = 120
        case fiveMinutes = 300

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .oneMinute: "每分钟"
            case .twoMinutes: "每 2 分钟"
            case .fiveMinutes: "每 5 分钟"
            }
        }
    }

    @Published var menuBarDisplayMode: MenuBarDisplayMode {
        didSet { defaults.set(menuBarDisplayMode.rawValue, forKey: Keys.menuBarDisplayMode) }
    }

    @Published var refreshInterval: RefreshInterval {
        didSet { defaults.set(refreshInterval.rawValue, forKey: Keys.refreshInterval) }
    }

    @Published var showFiveHourUsage: Bool {
        didSet { defaults.set(showFiveHourUsage, forKey: Keys.showFiveHourUsage) }
    }

    @Published var showWeeklyUsage: Bool {
        didSet { defaults.set(showWeeklyUsage, forKey: Keys.showWeeklyUsage) }
    }

    @Published var customCodexPath: String {
        didSet { defaults.set(customCodexPath, forKey: Keys.customCodexPath) }
    }

    @Published var showResetCredits: Bool {
        didSet { defaults.set(showResetCredits, forKey: Keys.showResetCredits) }
    }

    @Published var closePopoverOnOutsideClick: Bool {
        didSet { defaults.set(closePopoverOnOutsideClick, forKey: Keys.closePopoverOnOutsideClick) }
    }

    @Published var showDailyTokenUsage: Bool {
        didSet { defaults.set(showDailyTokenUsage, forKey: Keys.showDailyTokenUsage) }
    }

    @Published var dailyTokenRefreshInterval: RefreshInterval {
        didSet { defaults.set(dailyTokenRefreshInterval.rawValue, forKey: Keys.dailyTokenRefreshInterval) }
    }

    @Published var showTokenDollarEstimate: Bool {
        didSet { defaults.set(showTokenDollarEstimate, forKey: Keys.showTokenDollarEstimate) }
    }

    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var launchAtLoginError: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarDisplayMode = MenuBarDisplayMode(
            rawValue: defaults.string(forKey: Keys.menuBarDisplayMode) ?? ""
        ) ?? .detailed
        refreshInterval = RefreshInterval(
            rawValue: defaults.integer(forKey: Keys.refreshInterval)
        ) ?? .oneMinute
        // 未保存过的用户沿用原有行为，默认同时显示两个标准额度窗口。
        showFiveHourUsage = defaults.object(forKey: Keys.showFiveHourUsage) as? Bool ?? true
        showWeeklyUsage = defaults.object(forKey: Keys.showWeeklyUsage) as? Bool ?? true
        customCodexPath = defaults.string(forKey: Keys.customCodexPath) ?? ""
        showResetCredits = defaults.bool(forKey: Keys.showResetCredits)
        // 新增设置默认开启，延续原先面板在点击外部后自动收起的交互。
        closePopoverOnOutsideClick = defaults.object(forKey: Keys.closePopoverOnOutsideClick) as? Bool ?? true
        showDailyTokenUsage = defaults.bool(forKey: Keys.showDailyTokenUsage)
        dailyTokenRefreshInterval = RefreshInterval(
            rawValue: defaults.integer(forKey: Keys.dailyTokenRefreshInterval)
        ) ?? .oneMinute
        showTokenDollarEstimate = defaults.bool(forKey: Keys.showTokenDollarEstimate)
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
            launchAtLoginError = nil
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchAtLoginError = "无法更新登录启动设置。请从已构建的 .app 启动后重试。"
        }
    }

    private enum Keys {
        static let menuBarDisplayMode = "menuBarDisplayMode"
        static let refreshInterval = "refreshInterval"
        static let showFiveHourUsage = "showFiveHourUsage"
        static let showWeeklyUsage = "showWeeklyUsage"
        static let customCodexPath = "customCodexPath"
        static let showResetCredits = "showResetCredits"
        static let closePopoverOnOutsideClick = "closePopoverOnOutsideClick"
        static let showDailyTokenUsage = "showDailyTokenUsage"
        static let dailyTokenRefreshInterval = "dailyTokenRefreshInterval"
        static let showTokenDollarEstimate = "showTokenDollarEstimate"
    }
}
