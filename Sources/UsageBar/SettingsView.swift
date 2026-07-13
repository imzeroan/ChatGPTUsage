import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        Form {
            Section("显示") {
                Picker("菜单栏样式", selection: $settings.menuBarDisplayMode) {
                    ForEach(AppSettings.MenuBarDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                LabeledContent("实时预览") {
                    MenuBarRenderedLabel(settings: settings, store: store)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                }

                Picker("刷新频率", selection: $settings.refreshInterval) {
                    ForEach(AppSettings.RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .onChange(of: settings.refreshInterval) { _ in
                    store.restartRefreshLoop()
                }

                Toggle("显示 5 小时额度", isOn: $settings.showFiveHourUsage)

                Toggle("显示周额度", isOn: $settings.showWeeklyUsage)

                Toggle("点击其他位置时自动收起面板", isOn: $settings.closePopoverOnOutsideClick)

                Toggle("显示可用额度重置次数", isOn: $settings.showResetCredits)

                Text("仅在 Codex 返回可用重置次数时显示；它与 5 小时/周额度的自动重置时间不同。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("显示今日Token估值", isOn: $settings.showDailyTokenUsage)
                    .onChange(of: settings.showDailyTokenUsage) { _ in
                        store.restartDailyTokenRefreshLoop()
                    }

                Picker("Token刷新频率", selection: $settings.dailyTokenRefreshInterval) {
                    ForEach(AppSettings.RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .disabled(!settings.showDailyTokenUsage)
                .onChange(of: settings.dailyTokenRefreshInterval) { _ in
                    store.restartDailyTokenRefreshLoop()
                }

                Text("按本机时区，将本机 Codex 会话记录中的累计 Token 逐条取增量并按自然日相加；不含其他设备或 ChatGPT 功能，因此仅作估值。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("显示美元费用估算", isOn: $settings.showTokenDollarEstimate)
                    .disabled(!settings.showDailyTokenUsage)
                    .onChange(of: settings.showTokenDollarEstimate) { _ in
                        store.refreshDailyTokenUsageSoon()
                    }

                Text("按公开 API 标价估算本机可见会话；未知或未定价模型不计入金额，并会在面板提示。该数值不是账户账单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Codex 数据源") {
                LabeledContent("当前路径") {
                    Text(settings.customCodexPath.isEmpty ? "自动发现" : settings.customCodexPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(settings.customCodexPath.isEmpty ? .secondary : .primary)
                }

                HStack {
                    Button("选择 Codex 可执行文件…") {
                        chooseCodexExecutable()
                    }

                    if !settings.customCodexPath.isEmpty {
                        Button("恢复自动发现") {
                            settings.customCodexPath = ""
                            store.resetProvider()
                        }
                    }
                }

                Text("应用优先使用 ChatGPT 内置的 Codex；不会读取或保存登录令牌。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("启动") {
                Toggle(
                    "登录时启动",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    )
                )

                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("说明") {
                Text("UsageBar 展示的是 ChatGPT 账号关联的 Codex / Agentic Usage，而非图片、语音或上传额度。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Link(
                    "了解 Codex Usage",
                    destination: URL(string: "https://help.openai.com/en/articles/11369540-using-codex-with-chatgpt")!
                )
            }
        }
        .formStyle(.grouped)
        .padding(18)
        .frame(width: 540)
        .frame(minHeight: 410)
    }

    private func chooseCodexExecutable() {
        let panel = NSOpenPanel()
        panel.title = "选择 Codex 可执行文件"
        panel.message = "通常位于 ChatGPT.app/Contents/Resources/codex"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        settings.customCodexPath = url.path
        store.resetProvider()
    }
}
