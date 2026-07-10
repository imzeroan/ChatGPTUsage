# UsageBar

UsageBar 是一个原生 macOS 菜单栏工具，用于展示当前 ChatGPT 账号关联的 Codex / Agentic Usage 额度：5 小时窗口与周窗口的剩余百分比、重置时间、当前套餐等级和数据新鲜度。还可以在设置中选择是否显示可用的额度重置次数，以及按本机时区自然日汇总的今日Token估值。

它不会读取、复制或保存 ChatGPT access token。应用通过本机已登录的 Codex App Server 获取只读额度快照，因此需要已安装 ChatGPT（内置 Codex）或独立 Codex CLI，并完成 ChatGPT 登录。

启用“显示今日Token估值”后，应用只从本机 Codex 会话记录中提取 Token 计数并在面板左下角展示；不会读取或保存会话内容。它按会话内累计计数的相邻增量汇总，默认每分钟刷新（可在设置中调整），仅覆盖本机 Codex 会话，不代表其他设备、图片、语音或其他 ChatGPT 功能的总用量。

> 这不是所有 ChatGPT 功能额度的总览。图片、语音、文件上传等限额与 Codex / Agentic Usage 独立。

## 非官方声明

UsageBar 是独立的社区项目，未获 OpenAI 认可、赞助或关联。OpenAI、ChatGPT 和 Codex 是 OpenAI 的商标；它们在本文档中仅用于说明兼容的数据来源与使用场景。

## 运行

开发运行：

```bash
scripts/run-dev-app.sh
```

构建 `.app`：

```bash
scripts/build-app.sh
open dist/UsageBar.app
```

`dist/UsageBar.app` 仅为本机 ad-hoc 签名的开发构建，不应作为 GitHub Release 二进制分发。请从源码自行构建，或在面向他人分发前完成 Developer ID 签名和公证。

首次打开后，应用会优先寻找：

1. `/Applications/ChatGPT.app/Contents/Resources/codex`
2. `/Applications/Codex.app/Contents/Resources/codex`
3. `PATH` 中的 `codex`

如果定位失败，可在设置中手动选择可执行文件。

## 外观

- 菜单栏与弹窗共用额度颜色：5 小时为绿色，周额度为靛紫色；剩余低于 20% / 10% 时自动切换为橙色 / 红色。
- 设置中提供彩色标签、双色数字、迷你刻度、状态圆点和双色状态图标五种菜单栏样式，并支持实时预览。
- 弹窗额度条使用 50 段高密度离散短条，每段约代表 2% 额度。
- 面板展示 App Server 返回的套餐等级；可在设置中开启“可用额度重置次数”。开启后会横向展示可用的重置券，并在 App Server 提供时标注每张券的到期时间。该次数与 5 小时、周额度的自动重置时间不同。

## 数据与隐私

- 通过 `codex app-server --stdio` 调用本机 Codex 登录链路。
- 只解析计划类型、已用比例、窗口时长、重置时间与可用额度重置券的展示字段（状态、名称、发放/到期时间）。
- 本地缓存只保存上述展示数据，以便离线时展示最后一个快照。
- 不写入原始 App Server 响应、账户标识、邮箱、Cookie 或令牌。
- 项目不包含、也不应提交任何登录令牌、Cookie、私钥、签名证书或用户缓存数据。

## 已知边界

Codex App Server 是本机 Codex 组件提供的可变依赖。UsageBar 使用窗口时长而不是固定字段顺序识别“5 小时”和“周”额度，并在协议不兼容时明确提示更新 ChatGPT/Codex，而不会降级为抓取私有网页接口。

当前协议没有提供可靠的订阅起止或续费日期，因此应用只展示套餐等级，不把 Usage 窗口的 `resetsAt` 误作订阅失效时间。订阅周期请以 ChatGPT 的“设置 → 账户/账单”页面为准。

Codex App Server 并非本项目控制的稳定公开 API。ChatGPT 或 Codex 更新后，字段、可用性与行为都可能变化；请在升级后重新验证，并以你适用的 OpenAI 条款和组织策略为准。

## 开源与贡献

本项目采用 [MIT License](LICENSE)。提交前请阅读 [贡献指南](CONTRIBUTING.md)，并确认改动不包含个人路径、令牌、缓存或构建产物。
