# 贡献指南

## 开发环境

- macOS 13 或更高版本
- Swift 6 / Xcode Command Line Tools
- 已登录的 ChatGPT（内置 Codex）或 Codex CLI，仅用于本地联调

运行测试：

```bash
swift test
```

构建本地应用：

```bash
scripts/build-app.sh
```

## 提交要求

- 保持变更最小，并为协议解析或业务逻辑增加相应测试。
- 不要提交 `.build/`、`dist/`、图标中间产物、日志或本机用户设置。
- 不要提交 access token、refresh token、Cookie、授权请求头、账户标识、缓存快照、证书或私钥。
- 不要把 App Server 的内部字段或枚举名称当作公开套餐、价格或订阅周期展示。
- 未经确认，不要把本地 `codex app-server` 调用替换为网页抓取或直接读取认证文件的方案。

## 兼容性

Codex App Server 的协议可能随 ChatGPT/Codex 版本变化。涉及解析规则的改动应兼容 camelCase 与 snake_case，并在无法识别时安全降级为错误提示，而不是猜测额度或到期时间。

## 问题反馈

提交 Issue 时请提供 macOS、ChatGPT/Codex 与 UsageBar 版本、复现步骤和脱敏后的错误信息。请勿公开令牌、Cookie、账户邮箱、完整路径或原始 App Server 响应。
