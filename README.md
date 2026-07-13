# UsageBar

一个原生 macOS 菜单栏工具，用于查看当前 ChatGPT 账号关联的 Codex / Agentic Usage：5 小时额度、周额度、重置时间、套餐等级和数据新鲜度。它不读取、复制或保存 ChatGPT 登录令牌。

![UsageBar 弹出面板：5 小时额度、周额度、重置券与今日Token估值](assets/usage-panel.png)

## 能做什么

- 在菜单栏直接查看 5 小时和周额度的剩余比例；剩余较低时自动以橙色或红色提醒。
- 点击菜单栏项打开详情面板，查看重置时间、套餐等级、数据是否来自缓存，以及可用的额度重置券。
- 在设置中切换彩色标签、双色数字、迷你刻度、状态圆点和双色图标五种菜单栏样式。
- 可选显示「今日Token估值」与美元费用估算：按本机时区自然日汇总当前机器可见的 Codex 会话 Token 记录，并按已知模型公开标价推导金额。

> 这不是所有 ChatGPT 功能额度的总览。图片、语音、文件上传等限额与 Codex / Agentic Usage 独立。

## 快速开始

需要 macOS 13 或更高版本，并已安装、登录 ChatGPT（内置 Codex）或独立 Codex CLI。

```bash
git clone https://github.com/imzeroan/ChatGPTUsage.git
cd ChatGPTUsage
scripts/build-app.sh
open dist/UsageBar.app
```

应用启动后只出现在屏幕顶部的菜单栏，不会显示在 Dock 中。点击菜单栏项即可打开面板。

开发时可直接运行：

```bash
scripts/run-dev-app.sh
```

如果自动发现失败，请在设置中手动选择 Codex 可执行文件。应用会依次尝试：

1. `/Applications/ChatGPT.app/Contents/Resources/codex`
2. `/Applications/Codex.app/Contents/Resources/codex`
3. `PATH` 中的 `codex`

## 自定义显示

![UsageBar 设置页：菜单栏样式、额度刷新、重置券与今日Token估值](assets/settings.png)

设置页可调整菜单栏样式、额度刷新频率，以及是否显示可用额度重置次数、今日Token估值和美元费用估算。启用 Token 估值后，还可以单独选择它的刷新频率。

## 今日Token估值的口径

该功能只读取本机 Codex 数据目录中的 `sessions` 和 `archived_sessions` 会话记录，不读取或保存会话内容。数据目录优先使用 `CODEX_HOME`，未设置时为 `~/.codex`。它优先使用日志中的单次 Token 增量，并以累计计数的历史高水位抑制重复快照、累计回退和交错序列；只有缺少单次增量时才使用累计增长，再按本机时区的自然日相加。

因此，它是当前机器的估值，不是账户级总量，也不包含其他设备、云端任务或图片、语音等 ChatGPT 功能。面板会始终将其标为「今日Token估值」。

## 美元费用估算

启用后，应用会根据会话的 `turn_context` 模型记录，为每段 Token 增量匹配内置的公开 API 标价，并以 `xxx tokens = xx.xx$` 展示金额。当前内置 GPT-5.6 Sol / Terra / Luna、GPT-5.5、GPT-5.5 Cyber，以及代码审查使用的 GPT-5.3-Codex 费率。费用按单次增量计算，支持长上下文阶梯价和可识别的缓存写入；若本机 Codex trace 数据库记录了 Priority 请求，还会按对应模型的 Priority 价格估算。

模型不在费率表内、或日志没有关联模型时，该部分 Token 不会计入金额；面板会显示“含未定价模型”提醒。悬停「今日Token估值」右侧的信息图标，可查看输入总量、缓存占比和输出总量。该估算不是 ChatGPT 账户账单或实际扣费，以 Codex Usage Dashboard 为准。

## 数据与隐私

- 额度数据通过本机已登录的 `codex app-server --stdio` 读取。
- 仅解析面板需要的计划类型、额度比例、窗口时长、重置时间和重置券展示字段。
- 本地缓存只保存脱敏后的额度快照，以便临时离线时展示最后一次成功读取的数据。
- 不写入原始 App Server 响应、账户标识、邮箱、Cookie 或令牌。

## 已知边界

- Codex App Server 是本机 Codex 组件提供的可变依赖；ChatGPT 或 Codex 更新后，字段和可用性可能变化。遇到协议不兼容时，请更新 ChatGPT/Codex 后重试。
- 当前协议没有可靠的订阅起止或续费日期，因此应用只显示套餐等级，不会把额度窗口的重置时间当作订阅到期时间。
- `dist/UsageBar.app` 是本机 ad-hoc 签名的开发构建，不适合作为 GitHub Release 二进制分发。面向他人发布前，请使用 Developer ID 签名并完成公证。

## 非官方声明与贡献

UsageBar 是独立的社区项目，未获 OpenAI 认可、赞助或关联。OpenAI、ChatGPT 和 Codex 是 OpenAI 的商标；它们在本文档中仅用于说明兼容的数据来源与使用场景。

本项目采用 [MIT License](LICENSE)。欢迎提交 Issue 或 Pull Request；贡献前请阅读 [贡献指南](CONTRIBUTING.md)，并确认改动不包含个人路径、令牌、缓存或构建产物。
