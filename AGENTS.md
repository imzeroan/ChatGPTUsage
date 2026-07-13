# UsageBar 开发指南

## 项目概览

- 原生 macOS 菜单栏应用，Swift 6 / Swift Package Manager，最低支持 macOS 13。
- `UsageBarCore` 负责 Codex App Server 协议、展示模型与缓存；`UsageBar` 负责 SwiftUI 与 AppKit 界面。
- 应用是菜单栏应用（`LSUIElement = true`），启动后不显示 Dock 图标或主窗口。

## 常用命令

```bash
swift test
scripts/run-dev-app.sh
scripts/build-app.sh
```

- 发布前构建产物位于 `dist/UsageBar.app`，仅为本机 ad-hoc 签名开发包。
- 修改 `Resources/Info.plist`、`Resources/AppIcon.icns` 或打包脚本后，运行 `scripts/build-app.sh` 并验证签名：

```bash
codesign --verify --deep --strict --verbose=2 dist/UsageBar.app
```

## 数据与隐私边界

- 额度数据只能通过本机已登录的 `codex app-server` 读取；不得读取、输出或持久化 access token、Cookie、账户标识或原始服务端响应。
- 协议兼容处理应保留 camelCase 与 snake_case 字段支持；接口不可用时展示明确错误，不抓取私有网页接口。
- 本地缓存只保存 UI 所需的脱敏额度快照。
- 不提交 `.build`、`dist`、会话记录、用户缓存或凭据。

## 今日Token估值

- 数据仅来自本机 `~/.codex/sessions` 的会话日志，按单个会话内 `total_token_usage` 的相邻非负增量汇总，并依据本机时区事件时间归入自然日。
- 该数值必须始终标为“今日Token估值”或“本机 Codex 会话估值”；它不代表账户级总量，也不包含其他设备或其他 ChatGPT 功能。
- 不接入 `account/usage/read` 作为该功能的数据源。
- Token 扫描与额度刷新独立；尊重用户设置的 Token 刷新频率，并在用户关闭展示时停止扫描。

## 变更要求

- 改动核心映射、缓存或 Token 汇总逻辑时，为边界行为补充 `Tests/UsageBarCoreTests` 测试，并运行 `swift test`。
- 每次完成应用更新后，自动运行 `scripts/build-app.sh` 生成新的 `dist/UsageBar.app`，并执行 `codesign --verify --deep --strict --verbose=2 dist/UsageBar.app` 验证签名。
- 保持界面文案为中文，设置说明使用简明且可验证的口径。
